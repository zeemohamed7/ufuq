import SwiftUI
import UfuqModels

struct ChatInboxView: View {
    @Bindable var store: ChatInboxStore
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var search = ""
    @State private var filter: Filter = .all

    private enum Filter: String {
        case all = "All", unread = "Unread", projects = "Projects", privateChats = "Private"

        var symbol: String {
            switch self {
            case .all: "bubble.left.and.bubble.right"
            case .unread: "envelope.badge"
            case .projects: "folder"
            case .privateChats: "lock"
            }
        }
    }

    private var filters: [Filter] {
        switch authentication.role {
        case .student: [.all, .unread, .projects, .privateChats]
        case .supervisor, .industryPartner: [.all, .unread, .projects]
        case .coordinator: [.all, .unread, .privateChats]
        case nil: [.all, .unread]
        }
    }

    private var visibleRows: [ChatInboxRow] {
        store.rows.filter { row in
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case .unread: matchesFilter = row.unreadCount > 0
            case .projects: matchesFilter = !row.isPrivate
            case .privateChats: matchesFilter = row.isPrivate
            }
            return matchesFilter && (search.isEmpty ||
                row.title.localizedCaseInsensitiveContains(search) ||
                row.projectTitle.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                UfuqFilterBar(label: "Conversation filter", selection: $filter, options: filters,
                              title: { $0.rawValue }, symbol: { $0.symbol })
                if let error = store.error {
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        Text(error).font(.subheadline)
                        Button("Try again") { Task { await store.refresh() } }
                            .frame(minHeight: 44)
                    }
                    .foregroundStyle(UfuqTheme.ink)
                }
                if store.loading {
                    ProgressView("Loading conversations…").frame(maxWidth: .infinity)
                } else if visibleRows.isEmpty && store.error == nil {
                    ContentUnavailableView(
                        store.rows.isEmpty ? "No conversations yet" : "No matching conversations",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(store.rows.isEmpty
                            ? "Project discussions and private messages will appear here."
                            : "Try another filter or search.")
                    )
                } else {
                    ForEach(visibleRows) { row in
                        NavigationLink {
                            destination(row.id)
                        } label: {
                            conversationRow(row)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle("Chat", presentation: .root)
        .searchable(text: $search, prompt: "Search conversations")
        .refreshable { await store.refresh() }
    }

    @ViewBuilder private func destination(_ id: ChatConversationID) -> some View {
        switch id {
        case .project(let projectID):
            ProjectDiscussionView(projectID: projectID)
        case .blocker(let projectID, let blockerID, let coordinatorID):
            PrivateBlockerConversationView(projectID: projectID, blockerID: blockerID,
                                           coordinatorID: coordinatorID)
        }
    }

    private func conversationRow(_ row: ChatInboxRow) -> some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: row.isPrivate ? "lock.bubble" : "person.3")
                .font(.title3)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 44, height: 44)
                .background(UfuqTheme.action.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title).font(.headline)
                Text(row.isPrivate ? "Private · \(row.projectTitle)" : "Project discussion")
                    .font(.caption).foregroundStyle(.secondary)
                Text(row.message.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 6) {
                if let date = row.message.createdAt {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if row.unreadCount > 0 {
                    Text("\(row.unreadCount)")
                        .font(.caption.bold()).monospacedDigit()
                        .foregroundStyle(UfuqTheme.onAction)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(UfuqTheme.action, in: Capsule())
                        .accessibilityLabel("\(row.unreadCount) unread messages")
                }
            }
        }
        .padding(UfuqTheme.contentSpacing)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .ufuqGlass(radius: UfuqTheme.controlRadius, interactive: true)
        .contentShape(Rectangle())
    }
}
