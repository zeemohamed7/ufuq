import Observation
import SwiftUI
import UfuqModels

@MainActor
@Observable
final class CoordinatorBlockerStore {
    private(set) var items: [BlockerQueueItem] = []
    private(set) var loading = false
    private(set) var failed = false
    private(set) var hasLoaded = false
    private(set) var namesUnavailable = false
    private var requestID = UUID()
    private var ownerID: String?

    var openItems: [BlockerQueueItem] {
        items.filter { $0.report.status == .open }
    }

    func clear() {
        ownerID = nil
        requestID = UUID()
        items = []
        loading = false
        failed = false
        hasLoaded = false
        namesUnavailable = false
    }

    func load(uid: String) async {
        if ownerID != uid {
            clear()
            ownerID = uid
        }
        let request = UUID()
        requestID = request
        loading = !hasLoaded
        failed = false
        defer { if requestID == request { loading = false } }
        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: .coordinator)
            var namesByCohort: [String: [String: String]] = [:]
            var supervisorsByCohort: [String: [String: String]] = [:]
            var result: [BlockerQueueItem] = []
            var seenProjects = Set<String>()
            var missingNames = false
            for project in projects where seenProjects.insert(project.id).inserted {
                try Task.checkCancellation()
                let reports = try await FirebaseProjectBlockerService(projectID: project.id)
                    .load(studentID: nil, escalatedOnly: true)
                guard !reports.isEmpty else { continue }
                if namesByCohort[project.cohortID] == nil {
                    do {
                        let entries = try await FirebaseAcademicAccessService()
                            .academicDirectory(cohortID: project.cohortID, role: .student)
                        namesByCohort[project.cohortID] = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.displayName) })
                    } catch {
                        try Task.checkCancellation()
                        namesByCohort[project.cohortID] = [:]
                        missingNames = true
                    }
                }
                let directoryNames = namesByCohort[project.cohortID] ?? [:]
                var names = directoryNames.filter {
                    !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.contains("@")
                }
                do {
                    names = try await FirebaseProjectBlockerService(projectID: project.id)
                        .coordinatorNames(project: project, reports: reports, directoryNames: directoryNames)
                } catch {
                    try Task.checkCancellation()
                    missingNames = true
                }
                if reports.contains(where: { $0.escalatedBy != nil && $0.escalatedBy != $0.studentID }),
                   supervisorsByCohort[project.cohortID] == nil {
                    do {
                        let entries = try await FirebaseAcademicAccessService()
                            .academicDirectory(cohortID: project.cohortID, role: .supervisor)
                        supervisorsByCohort[project.cohortID] = Dictionary(
                            uniqueKeysWithValues: entries.filter {
                                !$0.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                !$0.displayName.contains("@")
                            }.map { ($0.id, $0.displayName) }
                        )
                    } catch {
                        try Task.checkCancellation()
                        supervisorsByCohort[project.cohortID] = [:]
                        missingNames = true
                    }
                }
                for report in reports {
                    if names[report.studentID] == nil { missingNames = true }
                    let escalator = report.escalatedBy.flatMap { id in
                        id == report.studentID ? names[id] : supervisorsByCohort[project.cohortID]?[id]
                    }
                    if report.escalatedBy != nil && escalator == nil { missingNames = true }
                    result.append(.init(project: project, report: report,
                                        studentName: names[report.studentID] ?? "Student name unavailable",
                                        escalatorName: escalator))
                }
            }
            guard !Task.isCancelled, requestID == request else { return }
            items = result.sorted {
                if ProjectBlocker.prioritizes($0.report, over: $1.report) { return true }
                if ProjectBlocker.prioritizes($1.report, over: $0.report) { return false }
                return $0.project.id < $1.project.id
            }
            namesUnavailable = missingNames
            hasLoaded = true
        } catch {
            guard !Task.isCancelled, requestID == request else { return }
            items = []
            hasLoaded = false
            namesUnavailable = false
            failed = true
        }
    }
}

struct CoordinatorBlockerQueueView: View {
    @Bindable var store: CoordinatorBlockerStore
    @Environment(AuthenticatedSession.self) private var session

    var body: some View {
        BlockerQueueView(
            kind: .escalated, items: store.items, loading: store.loading, hasLoaded: store.hasLoaded,
            error: store.failed ? "Check your cohort access and connection, then try again." : nil,
            namesUnavailable: store.namesUnavailable, reload: reload
        )
    }

    private func reload() async {
        guard let uid = session.account?.id, session.role == .coordinator else {
            store.clear()
            return
        }
        await store.load(uid: uid)
    }
}
