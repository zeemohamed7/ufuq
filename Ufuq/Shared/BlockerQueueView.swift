import SwiftUI
import UfuqModels

struct BlockerQueueItem: Identifiable {
    let project: Project
    let report: ProjectBlocker
    let studentName: String
    var escalatorName: String? = nil
    var id: String { "\(project.id)/\(report.id)" }
}

struct BlockerActionRow: View {
    let item: BlockerQueueItem
    let presentation: Presentation
    enum Presentation { case dashboard, supervisorDashboard, reported, escalated, student }
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var actionTitle: String {
        resolved || presentation == .student ? "View report" : "Review blocker"
    }
    private var resolved: Bool { item.report.status != .open }
    private var tint: Color {
        resolved ? SupervisionToneStyle.color(for: .approved, colorScheme: scheme) : UfuqTheme.destructive
    }
    private var statusTitle: String {
        if resolved { return "Resolved" }
        switch presentation {
        case .dashboard: return "Escalated blocker"
        case .supervisorDashboard: return item.report.isEscalated ? "Escalated blocker" : "Reported blocker"
        default: return "Open"
        }
    }

    private var metadata: String {
        [item.report.urgency.map { "\($0.title) urgency" }, item.report.category?.title]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        if presentation == .dashboard || presentation == .supervisorDashboard {
            Button(action: open) {
                UfuqActionQueueCard(symbol: "flag", tint: tint, status: statusTitle,
                                    title: item.studentName, subtitle: item.project.title)
            }
            .buttonStyle(.plain)
        } else {
            reportRow
        }
    }

    private var reportRow: some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: resolved ? "checkmark.circle" : "flag")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text(statusTitle)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                Text(item.project.title).font(.headline)
                if presentation != .student {
                    Text(item.studentName).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                if presentation == .student, item.report.isEscalated {
                    Label("Escalated to coordinator", systemImage: "arrow.up.circle")
                        .font(.footnote.weight(.medium)).foregroundStyle(UfuqTheme.destructive)
                } else if presentation != .reported, let escalator = item.report.escalatedBy, escalator != item.report.studentID {
                    Text("Escalated by \(item.escalatorName ?? "name unavailable")")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                let date = presentation == .reported || presentation == .student
                    ? item.report.createdAt : item.report.escalatedAt ?? item.report.createdAt
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                if !metadata.isEmpty {
                    Text(metadata).font(.caption.weight(.medium)).foregroundStyle(UfuqTheme.secondaryText)
                }
                Text(item.report.text).font(.subheadline).lineLimit(2)
                Button(actionTitle, action: open)
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .accessibilityLabel("\(actionTitle) for \(item.project.title), \(item.studentName)")
            }
            Spacer(minLength: 0)
        }
    }
}

struct BlockerQueueView: View {
    enum Kind { case reported, escalated }

    let kind: Kind
    let items: [BlockerQueueItem]
    let loading: Bool
    let hasLoaded: Bool
    let error: String?
    let namesUnavailable: Bool
    let reload: @MainActor () async -> Void

    @Environment(AuthenticatedSession.self) private var session
    @State private var selected: BlockerQueueItem?

    private var title: String { kind == .reported ? "Reported blockers" : "Escalated blockers" }
    private var requiredRole: UserRole { kind == .reported ? .supervisor : .coordinator }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if session.account == nil || session.role != requiredRole {
                    ContentUnavailableView("Sign in to view blockers", systemImage: "person.crop.circle.badge.exclamationmark")
                } else if loading || (!hasLoaded && error == nil) {
                    UfuqLoadingView("Loading blockers…").frame(maxWidth: .infinity)
                } else if let error {
                    ContentUnavailableView("Couldn’t load \(title.lowercased())",
                        systemImage: "exclamationmark.triangle",
                        description: Text(error))
                    Button("Try again") { Task { await reload() } }.buttonStyle(UfuqPrimaryButtonStyle())
                } else if items.isEmpty {
                    ContentUnavailableView("No \(title.lowercased())", systemImage: "checkmark.circle",
                        description: Text(kind == .reported
                            ? "Reports from your assigned projects will appear here."
                            : "New escalations from your authorised cohorts will appear here."))
                } else {
                    if namesUnavailable {
                        Label("Some student names are unavailable.", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    BlockerQueueList(presentation: kind == .reported ? .reported : .escalated, items: items) { selected = $0 }
                }
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle(title, presentation: .pushed)
        .task(id: "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")") { await reload() }
        .refreshable { await reload() }
        .sheet(item: $selected, onDismiss: { Task { await reload() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }
}

struct BlockerQueueList: View {
    let presentation: BlockerActionRow.Presentation
    let items: [BlockerQueueItem]
    let open: (BlockerQueueItem) -> Void
    @State private var visibleCount = 10
    private enum Filter: CaseIterable { case all, open, resolved }
    @State private var filter: Filter = .all

    private var reports: [BlockerQueueItem] {
        switch filter {
        case .all: items
        case .open: items.filter { $0.report.status == .open }
        case .resolved: items.filter { $0.report.status != .open }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            let filtered = reports
            let openCount = items.filter { $0.report.status == .open }.count
            UfuqFilterBar(
                label: "Blocker status", selection: $filter, options: Filter.allCases,
                title: { option in
                    switch option {
                    case .all: "All \(items.count)"
                    case .open: "Open \(openCount)"
                    case .resolved: "Resolved \(items.count - openCount)"
                    }
                }, symbol: { option in
                    switch option {
                    case .all: "tray"
                    case .open: "flag"
                    case .resolved: "checkmark.circle"
                    }
                }
            )
            .onChange(of: filter) { _, _ in visibleCount = 10 }
            if filtered.isEmpty {
                ContentUnavailableView(filter == .open ? "No open blockers" : "No resolved blockers",
                                       systemImage: "checkmark.circle")
            } else {
                UfuqGlassCard {
                    ForEach(Array(filtered.prefix(visibleCount))) { item in
                        if item.id != filtered.first?.id { Divider() }
                        BlockerActionRow(item: item, presentation: presentation) { open(item) }
                    }
                }
                if filtered.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: filtered.count, pageSize: 10)
                }
            }
        }
    }
}
