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
    private enum BlockerFilter: String, CaseIterable {
        case all = "All"
        case open = "Open"
        case escalated = "Escalated"
        case resolved = "Resolved"
    }

    @Bindable var store: SupervisorBlockerStore
    @Environment(AuthenticatedSession.self) private var session
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedFilter: BlockerFilter = .all
    @State private var selected: SupervisorBlockerItem?
    @State private var visibleCount = 10

    private var filteredItems: [SupervisorBlockerItem] {
        switch selectedFilter {
        case .all:
            return store.items
        case .open:
            return store.items.filter { $0.report.status == .open }
        case .escalated:
            return store.items.filter { $0.report.isEscalated }
        case .resolved:
            return store.items.filter { $0.report.status == .resolved }
        }
    }

    private func filterCount(_ filter: BlockerFilter) -> Int {
        switch filter {
        case .all: store.items.count
        case .open: store.items.filter { $0.report.status == .open }.count
        case .escalated: store.items.filter { $0.report.isEscalated }.count
        case .resolved: store.items.filter { $0.report.status == .resolved }.count
        }
    }

    private func resolverLabel(for item: SupervisorBlockerItem) -> String {
        guard let resolverID = item.report.resolvedBy else { return "Resolved" }
        if resolverID == session.account?.id {
            return "Resolved by you"
        }
        if item.project.supervisorIDs.contains(resolverID) {
            return "Resolved by supervisor"
        }
        return "Resolved by coordinator"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                if session.account == nil || session.role != .supervisor {
                    ContentUnavailableView("Sign In to View Blockers", systemImage: "person.crop.circle.badge.exclamationmark")
                } else if store.loading || (!store.hasLoaded && store.error == nil) {
                    ProgressView("Loading blockers…").frame(maxWidth: .infinity)
                } else if let error = store.error {
                    ContentUnavailableView("Unable to Load Blockers", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                    Button("Try again") { Task { await reload() } }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                } else if store.items.isEmpty {
                    ContentUnavailableView("No Reported Blockers", systemImage: "checkmark.circle")
                } else {
                    UfuqFilterBar(
                        label: "Blocker status filter",
                        selection: $selectedFilter,
                        options: BlockerFilter.allCases,
                        title: { "\($0.rawValue) \(filterCount($0))" },
                        symbol: { filter in
                            switch filter {
                            case .all: "tray"
                            case .open: "flag"
                            case .escalated: "exclamationmark.triangle"
                            case .resolved: "checkmark.circle"
                            }
                        }
                    )

                    if store.namesUnavailable {
                        Label("Some student names are unavailable.", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if filteredItems.isEmpty {
                        UfuqCard {
                            ContentUnavailableView(
                                "No Matching Blockers",
                                systemImage: "checkmark.circle",
                                description: Text("No blockers currently match this filter.")
                            )
                        }
                    } else {
                        ForEach(Array(filteredItems.prefix(visibleCount))) { item in
                            Button { selected = item } label: {
                                HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Text(item.studentName ?? "Student name unavailable")
                                                .font(.headline)
                                            Spacer(minLength: 4)
                                            statusBadge(for: item.report)
                                        }

                                        Text(item.project.title)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)

                                        HStack(spacing: 8) {
                                            if item.report.isSupervisorInitiated {
                                                Label("Escalated by supervisor", systemImage: "person.badge.shield.checkmark")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(UfuqTheme.action)
                                            }
                                            if let urgency = item.report.urgency {
                                                Text("\(urgency.title) urgency")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }

                                        Text(item.report.text)
                                            .font(.subheadline)
                                            .lineLimit(2)

                                        if item.report.status == .resolved {
                                            Divider()
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 6) {
                                                    Text(resolverLabel(for: item))
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(SupervisionToneStyle.color(for: .approved, colorScheme: colorScheme))
                                                    if let resolvedAt = item.report.resolvedAt {
                                                        Text("· \(resolvedAt.formatted(date: .abbreviated, time: .shortened))")
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                if let note = item.report.resolutionNote, !note.isEmpty {
                                                    Text(note)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(2)
                                                }
                                            }
                                        }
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
                        UfuqPaginationControl(visibleCount: $visibleCount, total: filteredItems.count, pageSize: 10)
                    }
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

    @ViewBuilder
    private func statusBadge(for report: ProjectBlocker) -> some View {
        if report.status == .resolved {
            SupervisionStatusBadge(
                text: "Resolved",
                color: SupervisionToneStyle.color(for: .approved, colorScheme: colorScheme)
            )
        } else if report.isEscalated {
            SupervisionStatusBadge(
                text: "Escalated",
                color: SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme)
            )
        } else {
            SupervisionStatusBadge(
                text: "Open",
                color: SupervisionToneStyle.color(for: .review, colorScheme: colorScheme)
            )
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
