import FirebaseFirestore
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
                UfuqSearchFilters {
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
                }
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
                            if !archived && unread > 0 { UfuqUnreadBadge(count: unread) }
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
                UfuqPageLoadingView("Loading conversations…").frame(maxWidth: .infinity)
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
                HStack(spacing: 0) {
                    NotificationBellLink(showsGlass: false)
                    Menu {
                        Button(ComposeMode.message.rawValue, systemImage: "person") { compose = .message }
                        Button(ComposeMode.group.rawValue, systemImage: "person.3") { compose = .group }
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Compose")
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .background { Color.clear.ufuqGlass(radius: 26, interactive: true) }
            }
            .sharedBackgroundVisibility(.hidden)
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
                }.tint(UfuqTheme.gold)
            }
        }
    }

    @ViewBuilder private func destination(_ id: ChatConversationID) -> some View {
        switch id {
        case .academic(let chat): AcademicConversationView(chat: chat)
        case .project(let projectID):
            ProjectDiscussionView(projectID: projectID)
        case .room(let projectID, let room):
            ProjectDiscussionView(projectID: projectID, room: room)
        case .blocker(let projectID, let blockerID, let coordinatorID):
            PrivateBlockerConversationView(projectID: projectID, blockerID: blockerID,
                                           coordinatorID: coordinatorID)
        }
    }

    private func avatarUserID(_ row: ChatInboxRow) -> String? {
        guard let uid = authentication.account?.id else { return nil }
        if let photoUserID = row.photoUserID { return photoUserID }
        switch row.id {
        case .academic(let chat): return chat.studentID == uid ? chat.supervisorID : chat.studentID
        case .room(_, let room): return room.isDirect ? room.memberIDs.first { $0 != uid } : nil
        case .blocker(_, _, let coordinatorID): return coordinatorID != uid ? coordinatorID : nil
        case .project: return nil
        }
    }

    private func conversationRow(_ row: ChatInboxRow) -> some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            UserAvatar(userID: avatarUserID(row), name: row.title, size: 44)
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
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                HStack {
                    Text(row.message?.text ?? "Start the conversation")
                        .font(.subheadline)
                        .fontWeight(row.unreadCount > 0 ? .semibold : .regular)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if row.unreadCount > 0 {
                        UfuqUnreadBadge(count: row.unreadCount)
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
            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
    }
}

private enum ComposeMode: String, Hashable {
    case message = "New message"
    case group = "New group"
}

private struct NewMessageView: View {
    struct Contact: Identifiable {
        let projectID: String
        let projectTitle: String
        let member: DiscussionMember
        var academic: AcademicChat? = nil
        var coordinator = false
        var id: String {
            if let academic, projectID.isEmpty { return ChatConversationID.academic(academic).preferenceKey }
            return "\(projectID.utf8.count)_\(projectID)\(member.id)"
        }
    }

    struct Destination: Hashable {
        let projectID: String
        let room: ProjectRoom
    }

    let mode: ComposeMode
    @Environment(AuthenticatedSession.self) private var session
    @Environment(ChatInboxStore.self) private var inbox: ChatInboxStore?
    @State private var contacts: [Contact] = []
    @State private var selected: [Contact] = []
    @State private var scope = ""
    private var scopes: [String] { Set(contacts.map(\.projectID)).sorted() }
    @State private var search = ""
    @State private var title = ""
    @State private var naming = false
    @State private var academicDestination: AcademicChat?
    @State private var destination: Destination?
    @State private var loading = true
    @State private var failed = false
    @State private var saving = false
    @State private var creationFailed = false

    private var matches: [Contact] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return contacts.filter { contact in
            (mode == .message || scope == contact.projectID) &&
            (query.isEmpty || [contact.member.name, contact.member.role, contact.projectTitle]
                .contains { $0.localizedCaseInsensitiveContains(query) })
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if failed {
                    Button("Couldn’t load contacts. Retry") { Task { await load() } }
                } else if contacts.isEmpty {
                    ContentUnavailableView("No contacts available", systemImage: "person.2",
                        description: Text(mode == .group ? "A group needs a project team or an assigned supervisor and cohort coordinator." : "Contacts appear once you have an academic assignment or an active project."))
                } else if naming {
                    Text("Group name").font(.headline)
                    TextField("Enter a group name", text: $title)
                        .padding(14).glassControl()
                    Text("\(title.count) / 60").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    Text("Participants · \(selected.count)").font(.headline)
                    ForEach(selected) { contact in contactLabel(contact) }
                } else {
                    if mode == .group && scopes.count > 1 {
                        Picker("Group context", selection: $scope) {
                            ForEach(scopes, id: \.self) { key in
                                Text(contacts.first { $0.projectID == key }?.projectTitle ?? key).tag(key)
                            }
                        }
                        .pickerStyle(.menu)
                        .onChange(of: scope) { selected = []; search = "" }
                    }
                    UfuqSearchField(title: "Search name, role or project", text: $search)
                    if mode == .group {
                        Text(contacts.first?.academic != nil
                            ? "Select your supervisor and coordinator"
                            : "Choose 2–19 people from this project · \(selected.count) selected")
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                        if !selected.isEmpty { selectedPeople }
                    }
                    let results = matches
                    if results.isEmpty {
                        Text("No matching contacts").foregroundStyle(UfuqTheme.secondaryText)
                    }
                    ForEach(results) { contact in
                        let checked = selected.contains { $0.id == contact.id }
                        Button {
                            if mode == .message {
                                if let chat = contact.academic { academicDestination = chat }
                                else { open([contact]) }
                            } else if checked {
                                selected.removeAll { $0.id == contact.id }
                            } else if selected.count < 19 {
                                selected.append(contact)
                                search = ""
                            }
                        } label: {
                            HStack {
                                contactLabel(contact)
                                Spacer()
                                if mode == .group {
                                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(UfuqTheme.action)
                                }
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!checked && selected.count >= 19)
                        .accessibilityAddTraits(checked ? .isSelected : [])
                        Divider().padding(.leading, 56)
                    }
                }
            }.padding(UfuqTheme.spacing)
        }
        .disabled(saving)
        .scrollDismissesKeyboard(.interactively)
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .navigationTitle(mode.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if mode == .group {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(naming ? "Create" : "Next") {
                        if naming { open(selected) } else { naming = true }
                    }
                    .disabled(saving || selected.count < 2 ||
                        (naming && (title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.count > 60)))
                }
                if naming {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Edit") { naming = false }.disabled(saving)
                    }
                }
            }
        }
        .overlay { if saving { ProgressView().padding().ufuqGlass() } }
        .alert("Couldn’t open chat", isPresented: $creationFailed) {
            Button("OK") {}
        } message: { Text("Check your connection and project access, then try again.") }
        .task(id: session.account?.id) { await load() }
        .navigationDestination(item: $academicDestination) { AcademicConversationView(chat: $0) }
        .navigationDestination(item: $destination) { chat in
            ProjectDiscussionView(projectID: chat.projectID, room: chat.room)
        }
    }

    private var selectedPeople: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(selected) { contact in
                    Button {
                        selected.removeAll { $0.id == contact.id }
                    } label: {
                        Label(contact.member.name, systemImage: "xmark.circle.fill")
                            .font(.subheadline).padding(.horizontal, 12).frame(minHeight: 44).ufuqGlass()
                    }.accessibilityLabel("Remove \(contact.member.name)")
                }
            }
        }
    }

    private func contactLabel(_ contact: Contact) -> some View {
        HStack(spacing: 12) {
            UserAvatar(userID: contact.member.id, name: contact.member.name, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(contact.member.name).font(.headline)
                Text("\(contact.member.role) · \(contact.projectTitle)").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            }
        }.multilineTextAlignment(.leading)
    }

    private func open(_ people: [Contact]) {
        guard !saving, let account = session.account, let first = people.first,
              people.allSatisfy({ $0.projectID == first.projectID }) else { return }
        let coordinator = session.role == .coordinator ? account : nil
        saving = true
        Task {
            defer { saving = false }
            do {
                let invited = people.first(where: \.coordinator)?.member.id
                if let academic = first.academic, let invited {
                    let group = try await academic.createGroup(title: title, coordinator: invited)
                    guard account.id == session.account?.id else { return }
                    await inbox?.refresh()
                    academicDestination = group
                    return
                }
                let room = try await ProjectRoom.open(project: first.projectID,
                    members: Set(people.map(\.member.id)).union([account.id]), title: title, coordinator: coordinator, invitedCoordinator: invited)
                guard account.id == session.account?.id else { return }
                destination = Destination(projectID: first.projectID, room: room)
                await inbox?.refresh()
            } catch { creationFailed = true }
        }
    }

    private func load() async {
        guard let uid = session.account?.id, let role = session.role else { return }
        loading = true
        failed = false
        contacts = []
        selected = []
        naming = false
        defer { if !Task.isCancelled { loading = false } }
        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: role)
            var list: [Contact] = []
            let active = projects.filter { $0.status == .active }
            for project in active {
                try Task.checkCancellation()
                var seen: Set<String> = [uid]
                for member in await DiscussionMember.roster(project) where seen.insert(member.id).inserted {
                    list.append(Contact(projectID: project.id, projectTitle: project.title, member: member))
                }
                if mode == .group && role != .coordinator {
                    var ids = project.coordinatorIDs
                    if ids.isEmpty, role != .industryPartner,
                       let id = try await AcademicChat.coordinator(for: project.cohortID) { ids = [id] }
                    if let id = ids.first, seen.insert(id).inserted {
                        let member = DiscussionMember(id: id, name: "Cohort coordinator", role: "Coordinator")
                        list.append(Contact(projectID: project.id, projectTitle: project.title, member: member, coordinator: true))
                    }
                }
            }
            try Task.checkCancellation()
            if mode == .group && role == .student && active.isEmpty {
                for (chat, peer) in try await AcademicChat.contacts(uid: uid, role: role) {
                    guard let id = try await AcademicChat.coordinator(for: chat.cohort),
                          id != uid, id != peer.id else { continue }
                    let name = "Academic support · " + peer.name
                    list.append(Contact(projectID: chat.cohort, projectTitle: name, member: peer, academic: chat))
                    let member = DiscussionMember(id: id, name: "Cohort coordinator", role: "Coordinator")
                    list.append(Contact(projectID: chat.cohort, projectTitle: name, member: member, academic: chat, coordinator: true))
                }
            }
            if mode == .message {
                let projectPeers = Set(list.map { $0.member.id })
                for (chat, peer) in try await AcademicChat.contacts(uid: uid, role: role)
                    where !projectPeers.contains(peer.id) {
                    list.append(Contact(projectID: "", projectTitle: "Academic supervision", member: peer, academic: chat))
                }
            }
            scope = list.map(\.projectID).sorted().first ?? ""
            contacts = list.sorted { $0.member.name.localizedCaseInsensitiveCompare($1.member.name) == .orderedAscending }
        } catch { if !Task.isCancelled { failed = true } }
    }
}

struct AcademicConversationView: View {
    let chat: AcademicChat
    @Environment(AuthenticatedSession.self) private var session
    @Environment(ChatInboxStore.self) private var inbox: ChatInboxStore?
    @Environment(\.scenePhase) private var phase
    @State private var draft = ""
    @State private var sending = false
    @State private var failed = false
    @State private var checking = true
    @State private var groupInfo = false
    @State private var newTitle = ""
    @State private var renameFailed = false
    @State private var readFailed = false
    @State private var readAttempt = 0

    private struct ReadRequest: Equatable {
        let uid: String?
        let messageID: String?
        let attempt: Int
    }

    private var messages: [ProjectMessage]? {
        guard let uid = session.account?.id else { return nil }
        return inbox?.academicMessages(chat, accountID: uid)
    }

    var body: some View {
        VStack {
            if let messages {
                if chat.groupID != nil {
                    Button("3 participants · Group info") {
                        newTitle = inbox?.academicTitle(chat) ?? ""
                        groupInfo = true
                    }.font(.subheadline).frame(minHeight: 44)
                } else {
                    Label("Private · Academic supervision", systemImage: "lock")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
                if messages.isEmpty {
                    ContentUnavailableView("No messages yet", systemImage: "bubble.left",
                                           description: Text("Send a message to start the conversation."))
                } else {
                    PrivateMessageList(messages: messages, uid: session.account?.id, names: chat.participantLabels)
                }
            } else if checking || inbox?.loading == true {
                UfuqPageLoadingView("Loading messages…")
            } else {
                ContentUnavailableView {
                    Label("Chat unavailable", systemImage: "lock")
                } description: {
                    Text("Check your connection and academic assignment.")
                } actions: {
                    Button("Retry") { Task { await inbox?.refresh() } }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            if messages != nil {
                VStack {
                    if readFailed {
                        UfuqFeedback(kind: .warning, message: "Couldn’t update the read status.") {
                            readAttempt += 1
                        }
                    }
                    if failed {
                        UfuqFeedback(kind: .error, message: "Couldn’t send the message. Try sending again.")
                    }
                    MessageComposerRow(sending: sending, canSend: !sending && ProjectMessage.validatedText(draft) != nil,
                                       send: { Task { await send() } }) {
                        TextField("Message", text: $draft, axis: .vertical)
                            .lineLimit(1...5).padding(12).frame(minHeight: 44)
                            .onChange(of: draft) { _, text in
                                if text.count > ProjectMessage.maximumLength {
                                    draft = String(text.prefix(ProjectMessage.maximumLength))
                                }
                            }
                    }
                }.padding(.horizontal, UfuqTheme.contentSpacing)
            }
        }
        .background { WorkspaceBackground().ignoresSafeArea() }
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(inbox?.academicTitle(chat) ?? "Academic supervision")
        .sheet(isPresented: $groupInfo) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    UfuqGlassCard {
                        Text("Student · Admin").font(.headline)
                        Text("Assigned supervisor")
                        Text("Cohort coordinator")
                    }
                    if session.account?.id == chat.studentID {
                        TextField("Group name", text: $newTitle).textFieldStyle(.roundedBorder)
                        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        Button("Save name") {
                            Task {
                                do {
                                    try await chat.thread.updateData(["title": title])
                                    groupInfo = false
                                } catch { renameFailed = true }
                            }
                        }.disabled(title.isEmpty || title.count > 60)
                        if renameFailed { Text("Couldn’t rename this group. Try again.") }
                    }
                    Spacer()
                }.padding().navigationTitle("Academic support")
                    .toolbar { Button("Done") { groupInfo = false } }
            }.presentationDetents([.medium, .large])
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.account?.id) {
            if messages == nil { await inbox?.refresh() }
            checking = false
        }
        .task(id: ReadRequest(uid: session.account?.id,
                              messageID: phase == .active ? messages?.last?.id : nil,
                              attempt: readAttempt)) {
            readFailed = false
            guard phase == .active, let uid = session.account?.id, let last = messages?.last else { return }
            do {
                try await FirebaseChatReadService().markRead(.academic(chat), uid: uid, messageID: last.id)
            } catch {
                guard !Task.isCancelled, uid == session.account?.id, last.id == messages?.last?.id else { return }
                readFailed = true
            }
        }
    }

    private func send() async {
        guard !sending, messages != nil, let uid = session.account?.id,
              let text = ProjectMessage.validatedText(draft) else { return }
        let original = draft
        sending = true
        failed = false
        defer { sending = false }
        do {
            let ref = chat.thread.collection("messages").document()
            try await ref.setData(["id": ref.documentID, "senderID": uid, "text": text,
                                   "createdAt": FieldValue.serverTimestamp()])
            if draft == original { draft = "" }
        } catch { failed = true }
    }
}
