import SwiftUI
import UfuqModels

struct ChatInboxView: View {
    @Bindable var store: ChatInboxStore
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var search = ""
    @State private var archived = false
    @State private var pending: PendingAction?
    @State private var opened: ChatConversationID?
    @State private var compose: ComposeMode?

    private struct PendingAction {
        let row: ChatInboxRow
        let action: ChatInboxStore.InboxAction
        var label: String { action == .leave ? "Leave group" : "Delete for me" }
        var explanation: String {
            action == .leave
                ? "You’ll lose access to this group and its messages. This won’t affect your project assignment."
                : "This hides the chat from your inbox until a new message arrives. The conversation history stays available to participants."
        }
    }
    @State private var filter: Filter = .all

    private enum Filter: String {
        case all = "All", unread = "Unread", projects = "Projects", privateChats = "Private"
    }

    private var filters: [Filter] {
        switch authentication.role {
        case .student: [.all, .unread, .projects, .privateChats]
        case .supervisor, .industryPartner: [.all, .unread, .projects, .privateChats]
        case .coordinator: [.all, .unread, .privateChats]
        case nil: [.all, .unread]
        }
    }

    private var visibleRows: [ChatInboxRow] {
        store.rows.filter { row in
            guard row.archived == archived else { return false }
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
        List {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                UfuqSearchField(title: "Search conversations", text: $search)
                UfuqFilterBar(label: "Conversation filter", selection: $filter, options: filters,
                              title: { $0.rawValue }, symbol: { option in
                    switch option {
                    case .all: "tray"
                    case .unread: "envelope.badge"
                    case .projects: "folder"
                    case .privateChats: "lock"
                    }
                })
                let saved = store.rows.filter(\.archived)
                if archived || !saved.isEmpty {
                    Button {
                        archived.toggle()
                        search = ""
                        filter = .all
                    } label: {
                        HStack {
                            Label(archived ? "Back to inbox" : "Archived (\(saved.count))",
                                  systemImage: archived ? "chevron.left" : "archivebox")
                            Spacer()
                            let unread = saved.reduce(0) { $0 + $1.unreadCount }
                            if !archived && unread > 0 { Text("\(unread) unread").font(.caption) }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(UfuqTheme.action)
                }
                if let error = store.error {
                    Text(error).font(.subheadline)
                    Button("Try again") { Task { await store.refresh() } }.buttonStyle(.plain)
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if store.loading && store.rows.isEmpty {
                ProgressView("Loading conversations…").frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            } else if visibleRows.isEmpty && store.error == nil {
                ContentUnavailableView(
                    archived ? "No archived chats found" : store.rows.isEmpty ? "No conversations yet" : "No matching conversations",
                    systemImage: archived ? "archivebox" : "bubble.left.and.bubble.right",
                    description: Text(archived ? "Swipe a chat in your inbox to archive it." : "Start a chat or try another filter.")
                )
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            } else {
                ForEach(visibleRows) { row in
                    Button { opened = row.id } label: { conversationRow(row) }
                        .buttonStyle(.plain)
                        .disabled(store.updating.contains(row.id.preferenceKey))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: UfuqTheme.spacing, bottom: 0, trailing: UfuqTheme.spacing))
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 44 + UfuqTheme.contentSpacing }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) { actions(row) }
                        .contextMenu { actions(row) }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .foregroundStyle(UfuqTheme.ink)
        .navigationDestination(item: $opened) { destination($0) }
        .confirmationDialog(pending?.row.title ?? "Chat", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { choice in
            Button(choice.label, role: .destructive) {
                Task { await store.perform(choice.action, on: choice.row.id) }
            }
        } message: { choice in Text(choice.explanation) }
        .alert("Chat update failed", isPresented: Binding(
            get: { store.actionError != nil }, set: { _ in store.actionError = nil }
        )) { Button("OK") {} } message: { Text(store.actionError ?? "") }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle("Chat", presentation: .root)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if authentication.role == .coordinator {
                    NavigationLink {
                        NewMessageView(mode: .message)
                    } label: {
                        Label("New message", systemImage: "square.and.pencil")
                    }
                } else {
                    Menu {
                        Button(ComposeMode.message.rawValue, systemImage: "person") { compose = .message }
                        Button(ComposeMode.group.rawValue, systemImage: "person.3") { compose = .group }
                    } label: {
                        Label("Compose", systemImage: "square.and.pencil")
                    }
                }
            }
        }
        .navigationDestination(item: $compose) { NewMessageView(mode: $0) }
        .refreshable { await store.refresh() }
    }

    @ViewBuilder private func actions(_ row: ChatInboxRow) -> some View {
        Button {
            Task { await store.perform(row.archived ? .restore : .archive, on: row.id) }
        } label: {
            Label(row.archived ? "Unarchive" : "Archive", systemImage: row.archived ? "tray" : "archivebox")
        }.tint(.indigo)
        if case .room(_, let room) = row.id {
            Button { pending = PendingAction(row: row, action: .hide) } label: {
                Label("Delete for me", systemImage: "trash")
            }.tint(UfuqTheme.destructive)
            if !room.isDirect {
                Button { pending = PendingAction(row: row, action: .leave) } label: {
                    Label("Leave group", systemImage: "rectangle.portrait.and.arrow.right")
                }.tint(.orange)
            }
        }
    }

    @ViewBuilder private func destination(_ id: ChatConversationID) -> some View {
        switch id {
        case .project(let projectID):
            ProjectDiscussionView(projectID: projectID)
        case .room(let projectID, let room):
            ProjectDiscussionView(projectID: projectID, room: room)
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
                        timestamp(row.message?.createdAt).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).font(.headline)
                        timestamp(row.message?.createdAt)
                    }
                }
                HStack(spacing: 5) {
                    if row.isPrivate {
                        Image(systemName: "lock.fill").font(.caption2).accessibilityLabel("Private")
                    }
                    if row.mentioned { Text("@You").foregroundStyle(UfuqTheme.action) }
                    Text(row.title == row.projectTitle ? "Project discussion" : row.projectTitle).lineLimit(2)
                }
                .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Text(row.message?.text ?? "Start the conversation")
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

private enum ComposeMode: String, Hashable {
    case message = "New message"
    case group = "New group"
}

private struct NewMessageView: View {
    let mode: ComposeMode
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
                            ProjectChatPicker(project: project, mode: mode)
                        } label: {
                            Label(project.title, systemImage: "bubble.left.and.bubble.right")
                        }
                    }
                }
            }
            .padding(UfuqTheme.spacing)
        }
        .background { WorkspaceBackground() }
        .navigationTitle(mode.rawValue)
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

private struct ProjectChatPicker: View {
    let project: Project
    let mode: ComposeMode
    @Environment(AuthenticatedSession.self) private var session
    @Environment(ChatInboxStore.self) private var inbox: ChatInboxStore?
    @State private var roster: [DiscussionMember] = []
    @State private var selected = Set<String>()
    @State private var title = ""
    @State private var room: ProjectRoom?
    @State private var loading = true
    @State private var saving = false
    @State private var failed = false

    private var canOpen: Bool {
        switch mode {
        case .message: selected.count == 1
        case .group: (2...19).contains(selected.count) && title.count <= 60 &&
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        WorkspacePage(title: mode.rawValue) {
            Text(project.title).font(.headline)
            if mode == .message {
                NavigationLink {
                    ProjectDiscussionView(projectID: project.id)
                } label: {
                    Label("Whole project", systemImage: "person.3")
                }
            } else {
                TextField("Group name", text: $title)
                    .padding().background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .disabled(saving)
                Text("\(title.count) / 60").font(.caption)
                    .foregroundStyle(title.count > 60 ? UfuqTheme.destructive : UfuqTheme.ink.opacity(0.7))
            }
            if loading {
                ProgressView()
            } else if mode == .group && roster.count < 2 {
                Text("You need at least two other project members to create a group.")
            } else if roster.isEmpty {
                Text("No other participants available.")
            } else {
                Text(mode == .group ? "Select 2–19 teammates · \(selected.count) selected" : "Select one teammate to message privately.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(roster) { person in
                Button {
                    if mode == .message {
                        selected = [person.id]
                    } else if !selected.insert(person.id).inserted {
                        selected.remove(person.id)
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(person.name).foregroundStyle(UfuqTheme.ink)
                            Text(person.role).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: selected.contains(person.id) ? "checkmark.circle.fill" : "circle")
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityAddTraits(selected.contains(person.id) ? .isSelected : [])
                .disabled(saving || (mode == .group && selected.count >= 19 && !selected.contains(person.id)))
            }
            if failed { Text("Couldn’t open this chat. Check your access and try again.").foregroundStyle(UfuqTheme.destructive) }
            Button(mode == .group ? "Create group" : "Message") {
                guard let uid = session.account?.id else { return }
                saving = true
                failed = false
                Task {
                    defer { saving = false }
                    do {
                        room = try await ProjectRoom.open(project: project.id, members: selected.union([uid]), title: title)
                        await inbox?.refresh()
                    } catch { failed = true }
                }
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(saving || !canOpen)
        }
        .task {
            roster = await DiscussionMember.roster(project).filter { $0.id != session.account?.id }
            loading = false
        }
        .navigationDestination(item: $room) { selectedRoom in
            ProjectDiscussionView(projectID: project.id, room: selectedRoom)
        }
    }
}
