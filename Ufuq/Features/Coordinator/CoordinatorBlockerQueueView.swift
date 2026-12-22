import SwiftUI
import UfuqModels

private struct CoordinatorBlockerItem: Identifiable {
    let project: Project
    let report: ProjectBlocker
    let studentName: String
    var id: String { "\(project.id)/\(report.id)" }
}

struct CoordinatorBlockerQueueView: View {
    @Environment(AuthenticatedSession.self) private var session
    @State private var items: [CoordinatorBlockerItem] = []
    @State private var selected: CoordinatorBlockerItem?
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if loading {
                    ProgressView("Loading escalations…").frame(maxWidth: .infinity)
                } else if failed {
                    ContentUnavailableView("Couldn’t load escalated blockers",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Check your cohort access and connection, then try again."))
                    Button("Try again") { Task { await load() } }.buttonStyle(UfuqPrimaryButtonStyle())
                } else if items.isEmpty {
                    ContentUnavailableView("No escalated blockers", systemImage: "checkmark.circle",
                        description: Text("New escalations from your authorised cohorts will appear here."))
                } else {
                    ForEach(items) { item in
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
                }
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle("Escalated blockers", presentation: .pushed)
        .task(id: session.account?.id) { await load() }
        .refreshable { await load() }
        .sheet(item: $selected, onDismiss: { Task { await load() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }

    private func load() async {
        guard let uid = session.account?.id, session.role == .coordinator else {
            loading = false
            failed = true
            return
        }
        loading = true
        failed = false
        defer { loading = false }
        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: .coordinator)
            var namesByCohort: [String: [String: String]] = [:]
            var result: [CoordinatorBlockerItem] = []
            for project in projects {
                try Task.checkCancellation()
                let reports = try await FirebaseProjectBlockerService(projectID: project.id)
                    .load(studentID: nil, escalatedOnly: true)
                guard !reports.isEmpty else { continue }
                if namesByCohort[project.cohortID] == nil {
                    let entries = try await FirebaseAcademicAccessService()
                        .academicDirectory(cohortID: project.cohortID, role: .student)
                    namesByCohort[project.cohortID] = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.displayName) })
                }
                guard let directoryNames = namesByCohort[project.cohortID] else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                let names = try await FirebaseProjectBlockerService(projectID: project.id)
                    .coordinatorNames(project: project, reports: reports, directoryNames: directoryNames)
                for report in reports {
                    result.append(.init(project: project, report: report,
                                        studentName: names[report.studentID] ?? "Student name unavailable"))
                }
            }
            guard !Task.isCancelled, session.account?.id == uid, session.role == .coordinator else { return }
            items = result.sorted { ProjectBlocker.prioritizes($0.report, over: $1.report) }
        } catch {
            guard !Task.isCancelled else { return }
            items = []
            failed = true
        }
    }
}
