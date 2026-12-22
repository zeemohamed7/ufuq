import Observation
import SwiftUI
import UfuqModels

struct CoordinatorBlockerItem: Identifiable {
    let project: Project
    let report: ProjectBlocker
    let studentName: String
    let escalatorName: String?
    var id: String { "\(project.id)/\(report.id)" }
}

@MainActor
@Observable
final class CoordinatorBlockerStore {
    private(set) var items: [CoordinatorBlockerItem] = []
    private(set) var loading = false
    private(set) var failed = false
    private(set) var hasLoaded = false
    private(set) var namesUnavailable = false
    private var requestID = UUID()

    var openItems: [CoordinatorBlockerItem] {
        items.filter { $0.report.status == .open }
    }

    func clear() {
        requestID = UUID()
        items = []
        loading = false
        failed = false
        hasLoaded = false
        namesUnavailable = false
    }

    func load(uid: String) async {
        let request = UUID()
        requestID = request
        items = []
        loading = true
        failed = false
        hasLoaded = false
        namesUnavailable = false
        defer { if requestID == request { loading = false } }
        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: .coordinator)
            var namesByCohort: [String: [String: String]] = [:]
            var supervisorsByCohort: [String: [String: String]] = [:]
            var result: [CoordinatorBlockerItem] = []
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
            failed = true
        }
    }
}

struct CoordinatorBlockerQueueView: View {
    @Bindable var store: CoordinatorBlockerStore
    @Environment(AuthenticatedSession.self) private var session
    @State private var selected: CoordinatorBlockerItem?
    @State private var visibleCount = 10

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if session.account == nil || session.role != .coordinator {
                    ContentUnavailableView("Sign in to view escalations", systemImage: "person.crop.circle.badge.exclamationmark")
                } else if store.loading || (!store.hasLoaded && !store.failed) {
                    ProgressView("Loading escalations…").frame(maxWidth: .infinity)
                } else if store.failed {
                    ContentUnavailableView("Couldn’t load escalated blockers",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Check your cohort access and connection, then try again."))
                    Button("Try again") { Task { await load() } }.buttonStyle(UfuqPrimaryButtonStyle())
                } else if store.items.isEmpty {
                    ContentUnavailableView("No escalated blockers", systemImage: "checkmark.circle",
                        description: Text("New escalations from your authorised cohorts will appear here."))
                } else {
                    if store.namesUnavailable {
                        Label("Some student names are unavailable.", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(Array(store.items.prefix(visibleCount))) { item in
                        Button { selected = item } label: {
                            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.studentName).font(.headline)
                                    Text(item.project.title).font(.subheadline).foregroundStyle(.secondary)
                                    HStack {
                                        Text(item.report.status == .open ? "Open" : "Resolved").bold()
                                        if let urgency = item.report.urgency {
                                            Text("· \(urgency.title) urgency")
                                        }
                                        if let category = item.report.category {
                                            Text("· \(category.title)")
                                        }
                                    }.font(.footnote).foregroundStyle(.secondary)
                                    Text(item.report.text).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .padding(UfuqTheme.spacing)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).multilineTextAlignment(.leading)
                    }
                    UfuqPaginationControl(visibleCount: $visibleCount, total: store.items.count, pageSize: 10)
                }
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle("Escalated blockers", presentation: .pushed)
        .task(id: "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")") { await load() }
        .refreshable { await load() }
        .sheet(item: $selected, onDismiss: { Task { await load() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }

    private func load() async {
        guard let uid = session.account?.id, session.role == .coordinator else {
            store.clear()
            return
        }
        await store.load(uid: uid)
    }
}
