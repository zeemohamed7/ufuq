import Observation
import SwiftUI
import UfuqModels

struct SupervisorBlockerItem: Identifiable {
    let project: Project
    let report: ProjectBlocker
    let studentName: String?

    var id: String { "\(project.id)/\(report.id)" }
}

@MainActor
@Observable
final class SupervisorBlockerStore {
    private(set) var items: [SupervisorBlockerItem] = []
    private(set) var loading = false
    private(set) var error: String?
    private(set) var namesUnavailable = false
    private(set) var hasLoaded = false
    private var requestID = UUID()

    var openCount: Int? {
        guard hasLoaded, !loading, error == nil else { return nil }
        return items.filter { $0.report.status == .open }.count
    }

    func clear() {
        requestID = UUID()
        items = []
        loading = false
        error = nil
        namesUnavailable = false
        hasLoaded = false
    }

    func load(uid: String) async {
        let request = UUID()
        requestID = request
        items = []
        loading = true
        error = nil
        namesUnavailable = false
        hasLoaded = false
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
                SupervisorBlockerItem(project: $0.project, report: $0.report,
                                      studentName: names["\($0.project.id)/\($0.report.studentID)"])
            }
            namesUnavailable = missingNames
            hasLoaded = true
        } catch {
            guard !Task.isCancelled, requestID == request else { return }
            self.error = "Couldn’t load reported blockers. Check your connection and project access."
        }
    }
}

struct SupervisorBlockerQueueView: View {
    @Bindable var store: SupervisorBlockerStore
    @Environment(AuthenticatedSession.self) private var session
    @State private var selected: SupervisorBlockerItem?
    @State private var visibleCount = 10

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                if session.account == nil || session.role != .supervisor {
                    ContentUnavailableView("Sign In to View Blockers", systemImage: "person.crop.circle.badge.exclamationmark")
                } else if store.loading || (!store.hasLoaded && store.error == nil) {
                    UfuqLoadingView("Loading blockers…").frame(maxWidth: .infinity)
                } else if let error = store.error {
                    ContentUnavailableView("Unable to Load Blockers", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                    Button("Try again") { Task { await reload() } }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                } else if store.items.isEmpty {
                    ContentUnavailableView("No Reported Blockers", systemImage: "checkmark.circle")
                } else {
                    if store.namesUnavailable {
                        Label("Some student names are unavailable.", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(store.items.prefix(visibleCount))) { item in
                        Button { selected = item } label: {
                            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.studentName ?? "Student name unavailable").font(.headline)
                                    Text(item.project.title).font(.subheadline).foregroundStyle(.secondary)
                                    Text(item.report.status == .open ? "Open" : "Resolved")
                                        .font(.footnote.weight(.semibold))
                                    if let urgency = item.report.urgency {
                                        Text("\(urgency.title) urgency").font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Text(item.report.text).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(UfuqTheme.contentSpacing)
                            .ufuqGlass(radius: UfuqTheme.controlRadius, interactive: true)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .multilineTextAlignment(.leading)
                    }
                    UfuqPaginationControl(visibleCount: $visibleCount, total: store.items.count, pageSize: 10)
                }
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle("Reported blockers", presentation: .pushed)
        .task(id: "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")") { await reload() }
        .refreshable { await reload() }
        .sheet(item: $selected, onDismiss: { Task { await reload() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }

    private func reload() async {
        guard let uid = session.account?.id, session.role == .supervisor else {
            store.clear()
            return
        }
        await store.load(uid: uid)
    }
}
