import SwiftUI
import UfuqModels

struct ChatInboxView: View {
    @Bindable var store: ChatInboxStore
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var search = ""
    @State private var filter: Filter = .all

    private enum Filter: String {
        case all = "All", unread = "Unread", projects = "Projects", privateChats = "Private"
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
                UfuqSearchField(title: "Search conversations", text: $search)
                UfuqFilterBar(label: "Conversation filter", selection: $filter, options: filters,
                              title: { $0.rawValue }, symbol: nil)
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
                    let rows = visibleRows
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            NavigationLink {
                                destination(row.id)
                            } label: {
                                conversationRow(row)
                            }
                            .buttonStyle(.plain)
                            if row.id != rows.last?.id {
                                Divider().padding(.leading, 44 + UfuqTheme.contentSpacing)
                            }
                        }
                    }
                }
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle("Chat", presentation: .root)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    NewMessageView()
                } label: {
                    Label("New message", systemImage: "square.and.pencil")
                }
            }
        }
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
            Text(row.title.split(separator: " ").prefix(2).map { String($0.prefix(1)) }.joined().uppercased())
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 44, height: 44)
                .background(UfuqTheme.action.opacity(0.15), in: Circle())
                .overlay(Circle().stroke(UfuqTheme.action.opacity(0.3)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.title).font(.headline).fixedSize()
                        Spacer(minLength: 6)
                        timestamp(row.message.createdAt).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).font(.headline)
                        timestamp(row.message.createdAt)
                    }
                }
                HStack(spacing: 5) {
                    if row.isPrivate {
                        Image(systemName: "lock.fill").font(.caption2).accessibilityLabel("Private")
                    }
                    Text(row.isPrivate ? row.projectTitle : "Project discussion").lineLimit(2)
                }
                .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Text(row.message.text)
                        .font(.subheadline)
                        .fontWeight(row.unreadCount > 0 ? .semibold : .regular)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if row.unreadCount > 0 {
                        Text("\(row.unreadCount)")
                            .font(.caption.bold()).monospacedDigit()
                            .foregroundStyle(UfuqTheme.onAction)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(UfuqTheme.action, in: Capsule())
                            .accessibilityLabel("\(row.unreadCount) unread messages")
                    }
                }
            }
        }
        .padding(.vertical, UfuqTheme.spacing)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func timestamp(_ date: Date?) -> some View {
        if let date {
            let time = date.formatted(date: .omitted, time: .shortened)
            Group {
                if Calendar.current.isDateInToday(date) {
                    Text(time)
                } else if Calendar.current.isDateInYesterday(date) {
                    Text("Yesterday, \(time)")
                } else if Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) {
                    Text(date, format: .dateTime.day().month(.abbreviated))
                } else {
                    Text(date, style: .date)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct NewMessageView: View {
    @Environment(AuthenticatedSession.self) private var session
    @State private var blockers = CoordinatorBlockerStore()
    @State private var projects: [Project] = []
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if failed {
                    Button("Couldn’t load conversations. Try again") { Task { await load() } }
                } else if session.role == .coordinator, let uid = session.account?.id {
                    let items = blockers.openItems.filter { $0.project.status == .active }
                    if items.isEmpty {
                        ContentUnavailableView("No open escalated blockers", systemImage: "lock.bubble")
                    }
                    ForEach(items) { item in
                        NavigationLink {
                            PrivateBlockerConversationView(projectID: item.project.id,
                                                           blockerID: item.report.id, coordinatorID: uid)
                        } label: {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(item.studentName).font(.headline)
                                    Text(item.project.title).font(.subheadline).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: "lock.fill") }
                        }
                    }
                } else {
                    if projects.isEmpty {
                        ContentUnavailableView("No active projects", systemImage: "folder")
                    }
                    ForEach(projects) { project in
                        NavigationLink {
                            ProjectDiscussionView(projectID: project.id)
                        } label: {
                            Label(project.title, systemImage: "bubble.left.and.bubble.right")
                        }
                    }
                }
            }
            .padding(UfuqTheme.spacing)
        }
        .background { WorkspaceBackground() }
        .navigationTitle("New message")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.account?.id) { await load() }
    }

    private func load() async {
        loading = true
        failed = false
        projects = []
        blockers.clear()
        guard let uid = session.account?.id, let role = session.role else { return }
        defer { if !Task.isCancelled { loading = false } }
        if role == .coordinator {
            await blockers.load(uid: uid)
            failed = blockers.failed
        } else {
            do {
                let assigned = try await FirebaseProjectService().projects(uid: uid, role: role)
                try Task.checkCancellation()
                projects = assigned.filter { $0.status == .active }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
