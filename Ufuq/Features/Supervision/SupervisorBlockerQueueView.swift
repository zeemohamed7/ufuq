import Observation
import SwiftUI
import UfuqModels

@MainActor
@Observable
final class SupervisorBlockerStore {
    private(set) var items: [BlockerQueueItem] = []
    private(set) var loading = false
    private(set) var error: String?
    private(set) var namesUnavailable = false
    private(set) var hasLoaded = false
    private var requestID = UUID()
    private var ownerID: String?

    var openItems: [BlockerQueueItem] {
        items.filter { $0.report.status == .open }
    }

    var openCount: Int? {
        guard hasLoaded, !loading, error == nil else { return nil }
        return openItems.count
    }

    func clear() {
        ownerID = nil
        requestID = UUID()
        items = []
        loading = false
        error = nil
        namesUnavailable = false
        hasLoaded = false
    }

    func load(uid: String) async {
        if ownerID != uid {
            clear()
            ownerID = uid
        }
        let request = UUID()
        requestID = request
        loading = !hasLoaded
        error = nil
        defer { if requestID == request { loading = false } }

        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: .supervisor)
            let directory = FirebaseProjectMessagingService()
            let reports = try await SupervisorBlockerLoader.load(projects: projects) { project in
                try await FirebaseProjectBlockerService(projectID: project.id).load(studentID: nil)
            }
            var names: [String: String] = [:]
            var attemptedNames = Set<String>()
            var missingNames = false
            for item in reports {
                try Task.checkCancellation()
                let key = "\(item.project.id)/\(item.report.studentID)"
                guard attemptedNames.insert(key).inserted else { continue }
                do {
                    if let name = try await directory.studentDisplayName(
                        projectID: item.project.id, studentID: item.report.studentID
                    ) {
                        names[key] = name
                    } else {
                        missingNames = true
                    }
                } catch {
                    try Task.checkCancellation()
                    missingNames = true
                }
            }
            guard !Task.isCancelled, requestID == request else { return }
            items = reports.map {
                BlockerQueueItem(project: $0.project, report: $0.report,
                                      studentName: names["\($0.project.id)/\($0.report.studentID)"] ?? "Student name unavailable")
            }
            namesUnavailable = missingNames
            hasLoaded = true
        } catch {
            guard !Task.isCancelled, requestID == request else { return }
            items = []
            hasLoaded = false
            namesUnavailable = false
            self.error = "Couldn’t load reported blockers. Check your connection and project access."
        }
    }
}

struct SupervisorBlockerQueueView: View {
    @Bindable var store: SupervisorBlockerStore
    @Environment(AuthenticatedSession.self) private var session

    var body: some View {
        BlockerQueueView(
            kind: .reported, items: store.items, loading: store.loading, hasLoaded: store.hasLoaded,
            error: store.error,
            namesUnavailable: store.namesUnavailable, reload: reload
        )
    }

    private func reload() async {
        guard let uid = session.account?.id, session.role == .supervisor else {
            store.clear()
            return
        }
        await store.load(uid: uid)
    }
}
