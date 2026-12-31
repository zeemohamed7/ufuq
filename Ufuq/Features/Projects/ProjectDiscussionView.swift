import SwiftUI
import UfuqModels

struct ProjectDiscussionView: View {
    let projectID: String
    var studentID: String?
    var room: ProjectRoom?
    @State private var showingInfo = false
    @State private var searching = false
    @State private var query = ""
    @State private var editing: ProjectMessage?
    @State private var deleting: ProjectMessage?
    @State private var savedDraft = ""
    @State private var showingReaders: ProjectMessage?
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var showingProgress = false
    @Environment(ChatInboxStore.self) private var inbox: ChatInboxStore?
    @Environment(\.scenePhase) private var scenePhase

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composerFocused: Bool
    @State private var viewModel = ProjectDiscussionViewModel()
    @State private var draft = ""
    @State private var isNearBottom = true
    @State private var readError: String?

    private let bottomAnchor = "project-discussion-bottom"

    private var sessionKey: String {
        "\(projectID)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")"
    }

    private var validDraft: String? {
        ProjectMessage.validatedText(draft)
    }

    private var chatContent: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if searching {
                    UfuqSearchField(title: "Search messages", text: $query).padding(.horizontal)
                        .task(id: query.isEmpty) {
                            guard !query.isEmpty else { return }
                            while !Task.isCancelled && viewModel.canLoadMore && !viewModel.isLoadingOlder {
                                await viewModel.loadOlder()
                                if viewModel.olderError != nil { break }
                            }
                        }
                    if !query.isEmpty && entries.isEmpty {
                        Text(viewModel.canLoadMore ? "Searching earlier messages…" : "No matches")
                            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
                if room == nil && !searching && viewModel.project?.status == .active, !viewModel.accessRevoked {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        if let checkpoint = timeline.urgentCheckpoint(at: context.date) {
                            checkpointBanner(checkpoint.node, days: checkpoint.days)
                        }
                    }
                }
                if let loadError = viewModel.loadError, !viewModel.messages.isEmpty {
                    inlineError(loadError, actionTitle: "Try again") {
                        Task { await retryLoading() }
                    }
                }
                if let readError {
                    UfuqFeedback(kind: .warning, message: readError) { markRead() }
                }
                conversation(proxy: proxy)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if !searching && (viewModel.canSend || viewModel.sendError != nil) {
                    composer
                } else if let project = viewModel.project, project.status != .active {
                    Text("Discussion closed").font(.footnote).foregroundStyle(UfuqTheme.secondaryText).padding()
                }
            }
            .background { WorkspaceBackground() }
            .foregroundStyle(UfuqTheme.ink)
            .toolbar(.hidden, for: .tabBar)
        }
    }

    private var chatWithDialogs: some View {
        chatContent
            .toolbar { chatToolbar }
            .sheet(isPresented: $showingInfo) {
                participantSheet.modifier(UfuqSuccessHost(sessionKey: sessionKey))
            }
            .sheet(item: $showingReaders) { message in
                NavigationStack {
                    WorkspacePage(title: "Read by") {
                        ForEach(readers(message)) { person in
                            Label(person.name, systemImage: "checkmark.circle")
                        }
                        if readers(message).isEmpty { Text("No read receipts yet.") }
                    }
                }.presentationDetents([.medium, .large])
            }
            .ufuqConfirmation("Delete this message for everyone?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), presenting: deleting) { message in
                Button("Delete for everyone", role: .destructive) {
                    Task { if await viewModel.change(message, text: nil), editing?.id == message.id { endEdit() } }
                }
            } message: { _ in
                Text("This removes the message from the project discussion for all participants.")
            }
            .alert("Message update failed", isPresented: Binding(
                get: { viewModel.actionError != nil }, set: { _ in viewModel.actionError = nil }
            )) { Button("OK") {} } message: { Text(viewModel.actionError ?? "") }
    }

    var body: some View {
        chatWithDialogs
            .task(id: viewModel.project?.id) {
                timeline = JourneyTimeline(milestones: [])
                guard let project = viewModel.project, project.status == .active,
                      let account = authentication.account, let role = authentication.role,
                      role == .student || role == .supervisor else { return }
                if let loaded = try? await FirebaseProjectService().journey(
                    project: project, uid: account.id, role: role, studentID: studentID
                ), !Task.isCancelled { timeline = loaded }
            }
            .sheet(isPresented: $showingProgress) {
                if let project = viewModel.project {
                    WorkspaceMilestonesPreview(project: project, milestones: timeline.milestones, timeline: timeline, showsProgress: true)
                }
            }
            .onChange(of: viewModel.messages.last) { markRead() }
            .onChange(of: scenePhase) { markRead() }
            .onChange(of: showingProgress) { markRead() }
            .onChange(of: isNearBottom) { markRead() }
            .onChange(of: showingInfo) { markRead() }
            .onChange(of: searching) { markRead() }
            .onChange(of: showingReaders) { markRead() }
            .navigationBarTitleDisplayMode(.inline)
            .task(id: sessionKey) {
                isNearBottom = true
                await viewModel.start(
                    projectID: projectID,
                    accountID: authentication.account?.id,
                    role: authentication.role, room: room, interactive: true
                )
            }
            .onChange(of: sessionKey) { resetChat() }
            .onChange(of: viewModel.accessRevoked) {
                if viewModel.accessRevoked { resetChat() }
            }
            .onDisappear { viewModel.stop() }
    }

    @ViewBuilder
    private func conversation(proxy: ScrollViewProxy) -> some View {
        if viewModel.isLoading && viewModel.messages.isEmpty {
            UfuqPageLoadingView("Loading discussion…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = viewModel.loadError, viewModel.messages.isEmpty {
            VStack(spacing: UfuqTheme.contentSpacing) {
                ContentUnavailableView("Unable to Load Discussion", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
                Button("Try again") { Task { await retryLoading() } }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .padding(.horizontal, UfuqTheme.spacing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.messages.isEmpty {
            emptyState
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if viewModel.canLoadMore || viewModel.isLoadingOlder {
                        Button {
                            Task { await viewModel.loadOlder() }
                        } label: {
                            if viewModel.isLoadingOlder {
                                UfuqLoadingView("Loading earlier messages…")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            } else {
                                Label("Load earlier messages", systemImage: "arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UfuqTheme.action)
                        .disabled(viewModel.isLoadingOlder)
                    }
                    if let olderError = viewModel.olderError {
                        inlineError(olderError, actionTitle: "Retry") {
                            Task { await viewModel.loadOlder() }
                        }
                    }
                    ForEach(entries) { entry in
                        switch entry.content {
                        case .date(let title):
                            dateSeparator(title)
                        case .message(let message, let first, let last):
                            if let event = message.membershipEvent {
                                membershipActivity(event)
                            } else {
                                messageRow(message, first: first, last: last)
                            }
                        }
                    }
                    if let namesError = viewModel.namesError {
                        inlineError(namesError, actionTitle: "Retry") {
                            viewModel.retryParticipantNames()
                        }
                    }
                    Color.clear.frame(height: 1).id(bottomAnchor)
                }
                .padding(.horizontal, UfuqTheme.spacing)
                .padding(.vertical, UfuqTheme.contentSpacing)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.top, for: .alignment)
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { old, new in
                if new < old && isNearBottom { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY < 140
            } action: { _, nearBottom in
                isNearBottom = nearBottom
            }
            .onChange(of: viewModel.latestMessageID) { oldID, newID in
                guard newID != nil else { return }
                let isOwnMessage = viewModel.latestSenderID == authentication.account?.id
                guard oldID == nil || isNearBottom || isOwnMessage else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
            }
        }
    }

    private var entries: [ProjectDiscussionEntry] {
        var result: [ProjectDiscussionEntry] = []
        var previousDate: Date?
        let messages = query.isEmpty ? viewModel.messages : viewModel.messages.filter {
            $0.deletedAt == nil && ($0.text.localizedCaseInsensitiveContains(query) ||
                $0.membershipEvent.map { membershipActivityTitle($0).localizedCaseInsensitiveContains(query) } == true)
        }
        for (index, message) in messages.enumerated() {
            if let date = message.createdAt,
               previousDate.map({ !Calendar.current.isDate($0, inSameDayAs: date) }) ?? true {
                result.append(.date(id: "date-\(Calendar.current.startOfDay(for: date).timeIntervalSince1970)",
                                    title: dateTitle(date)))
            }
            let first = index == 0 || !message.continues(messages[index - 1])
            let last = index == messages.count - 1 || !messages[index + 1].continues(message)
            result.append(ProjectDiscussionEntry(id: "message-" + message.id, content: .message(message, first, last)))
            if let date = message.createdAt { previousDate = date }
        }
        return result
    }

    private var emptyState: some View {
        VStack(spacing: UfuqTheme.contentSpacing) {
            JourneyPlanetArtwork(asset: "JourneyOrbit")
                .frame(width: 82, height: 82)
                .accessibilityHidden(true)
            Text("No messages yet")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Start a conversation with your project team.")
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(UfuqTheme.spacing)
        .frame(maxWidth: 340)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if editing != nil {
                HStack {
                    Label("Editing message", systemImage: "pencil")
                    Spacer()
                    Button("Cancel") { endEdit() }.disabled(viewModel.isSending)
                }.font(.subheadline)
            }
            if let prefix = mentionPrefix {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(viewModel.members.filter {
                            $0.id != authentication.account?.id && (prefix.isEmpty || $0.name.localizedCaseInsensitiveContains(prefix))
                        }) { person in
                            Button("@"+person.name) {
                                draft = String(draft.dropLast(prefix.count)) + person.name + " "
                                composerFocused = true
                            }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            if editing == nil, let sendError = viewModel.sendError {
                HStack(alignment: .firstTextBaseline, spacing: UfuqTheme.compactSpacing) {
                    Text(sendError)
                        .font(.footnote)
                        .foregroundStyle(UfuqTheme.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Retry") {
                        Task {
                            let text = viewModel.failedText
                            if await viewModel.retryFailedMessage(), validDraft == text {
                                draft = ""
                            }
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                    .disabled(viewModel.isSending)
                }
            }
            MessageComposerRow(sending: viewModel.isSending, canSend: canSubmit, send: sendDraft) {
                TextField("Message", text: $draft, axis: .vertical)
                    .disabled(editing != nil && viewModel.isSending)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .font(.body)
                    .padding(.horizontal, UfuqTheme.contentSpacing)
                    .padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Message")
                    .accessibilityHint("Messages can be up to \(ProjectMessage.maximumLength) characters.")
            }
            if draft.count > 1_800 {
                Text("\(draft.count) / \(ProjectMessage.maximumLength)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(draft.count > ProjectMessage.maximumLength
                                     ? UfuqTheme.destructive : UfuqTheme.ink.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityLabel("\(draft.count) of \(ProjectMessage.maximumLength) characters")
            }
        }
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .padding(.vertical, UfuqTheme.compactSpacing)
    }

    private var canSubmit: Bool {
        guard let validDraft, validDraft != editing?.text else { return false }
        return validDraft.count <= ProjectMessage.maximumLength &&
            viewModel.canSend && !viewModel.isSending && !viewModel.isLoading
    }

    private func markRead() {
        guard scenePhase == .active, isNearBottom, !showingInfo, !searching, showingReaders == nil, !showingProgress, !viewModel.accessRevoked,
              let account = authentication.account, viewModel.project?.id == projectID,
              let latest = viewModel.messages.last, let date = latest.createdAt else { return }
        let conversation = viewModel.conversation
        Task {
            do {
                try await FirebaseChatReadService().markRead(conversation, uid: account.id, messageID: latest.id)
                inbox?.confirmRead(conversation, uid: account.id, through: latest)
                guard authentication.account?.id == account.id else { return }
                if room == nil { DiscussionReadState.markRead(date, projectID: projectID, accountID: account.id) }
                readError = nil
            } catch {
                guard authentication.account?.id == account.id else { return }
                readError = "Couldn’t update the read status."
            }
        }
    }

    private func checkpointBanner(_ node: JourneyTimeline.Node, days: Int) -> some View {
        let tint = days < 0 ? UfuqTheme.destructive : UfuqTheme.gold
        let status = days < 0 ? "Overdue" : days == 0 ? "Due today" : days == 1 ? "Due tomorrow" : "Due in \(days) days"
        return Button {
            composerFocused = false
            showingProgress = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "pin.fill")
                Text(node.title ?? node.stage.workspaceTitle).foregroundStyle(UfuqTheme.ink).lineLimit(2)
                Spacer(minLength: 4)
                Text(status).bold()
                Image(systemName: "chevron.right").font(.caption)
            }
            .font(.subheadline).foregroundStyle(tint)
            .padding(.horizontal, 16).frame(minHeight: 46)
            .background(tint.opacity(0.1))
        }
        .buttonStyle(.plain).accessibilityHint("View milestone progress")
    }

    private func messageRow(_ message: ProjectMessage, first: Bool, last: Bool) -> some View {
        let own = message.senderID == authentication.account?.id
        let supervisor = viewModel.project?.supervisorIDs.contains(message.senderID) == true
        let partner = viewModel.project?.industryPartnerIDs.contains(message.senderID) == true
        let role = message.senderID == (viewModel.liveRoom ?? room)?.coordinatorID ? "Coordinator" : supervisor ? "Supervisor" : viewModel.project?.studentIDs.contains(message.senderID) == true ? "Student" : partner ? "Industry partner" : "Former member"
        let name = viewModel.members.first(where: { $0.id == message.senderID })?.name ?? (supervisor ? viewModel.project?.supervisorDisplayName(for: message.senderID) : viewModel.studentNames[message.senderID])
        let showsAvatar = !own && room?.isDirect != true
        let avatarName = name ?? role
        return VStack(alignment: own ? .trailing : .leading, spacing: 4) {
            if first && !own {
                let label = name.map { "\($0) · \(role)" } ?? role
                Text(viewModel.liveRoom?.adminID == message.senderID ? label + " · Admin" : label)
                    .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                    .padding(.leading, showsAvatar ? 40 : 0)
            }
            HStack(alignment: .bottom, spacing: 8) {
                if showsAvatar {
                    UserAvatar(userID: message.senderID, name: avatarName, size: 32)
                }
                Text(message.text)
                    .italic(message.deletedAt != nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(own ? UfuqTheme.onAction : UfuqTheme.ink)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(own ? UfuqTheme.action : UfuqTheme.surface, in: UnevenRoundedRectangle(
                        topLeadingRadius: !own && !first ? 5 : 18,
                        bottomLeadingRadius: own ? 18 : 5,
                        bottomTrailingRadius: own ? 5 : 18,
                        topTrailingRadius: own && !first ? 5 : 18))
                    .contextMenu {
                        if own && viewModel.canSend && message.deletedAt == nil && message.createdAt != nil {
                            Button("Edit", systemImage: "pencil") {
                                if editing == nil { savedDraft = draft }
                                searching = false
                                query = ""
                                editing = message
                                draft = message.text
                                composerFocused = true
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = message }
                        }
                        if message.deletedAt == nil {
                            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
                            if own { Button("Read by", systemImage: "checkmark") { showingReaders = message } }
                        }
                    }
            }
            if message.mentionIDs?.contains(authentication.account?.id ?? "") == true {
                Text("Mentioned you").font(.caption2).foregroundStyle(UfuqTheme.action)
                    .padding(own ? .trailing : .leading, showsAvatar ? 40 : 0)
            }
            if last || message.editedAt != nil {
                HStack(spacing: 4) {
                    if message.deletedAt == nil && message.editedAt != nil { Text("Edited") }
                    if own && message.deletedAt == nil && !readers(message).isEmpty {
                        Button("Read by \(readers(message).count)") { showingReaders = message }
                    }
                    Text(message.createdAt?.formatted(date: .omitted, time: .shortened) ?? "Sending…")
                }
                    .font(.caption2).foregroundStyle(UfuqTheme.secondaryText)
                    .padding(own ? .trailing : .leading, showsAvatar ? 40 : 0)
            }
        }
        .padding(.top, first ? 8 : 0)
        .padding(own ? .leading : .trailing, 44)
        .frame(maxWidth: .infinity, alignment: own ? .trailing : .leading)
        .accessibilityElement(children: .combine)
    }

    private func dateSeparator(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(UfuqTheme.secondaryText)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .padding(.vertical, 6)
            .background(UfuqTheme.surface.opacity(0.82), in: Capsule())
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Messages from \(title)")
    }

    private func membershipActivityTitle(_ event: ProjectMessage.MembershipEvent) -> String {
        let currentRoom = viewModel.liveRoom ?? room
        let name = event.subjectID == authentication.account?.id ? "You"
            : viewModel.members.first(where: { $0.id == event.subjectID })?.name
                ?? viewModel.membershipNames[event.subjectID]
                ?? viewModel.studentNames[event.subjectID]
                ?? viewModel.project?.supervisorDisplayName(for: event.subjectID)
                ?? (event.subjectID == currentRoom?.coordinatorID ? currentRoom?.coordinatorName : nil)
                ?? "A member"
        let verb = event.subjectID == authentication.account?.id ? "were" : "was"
        return event.kind == .added ? "\(name) \(verb) added to the group" : "\(name) \(verb) removed from the group"
    }

    private func membershipActivity(_ event: ProjectMessage.MembershipEvent) -> some View {
        Text(membershipActivityTitle(event))
            .font(.caption.weight(.medium))
            .foregroundStyle(UfuqTheme.secondaryText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, UfuqTheme.contentSpacing).padding(.vertical, 6)
            .background(UfuqTheme.surface.opacity(0.82), in: Capsule())
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
    }

    private func inlineError(_ message: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(UfuqTheme.destructive)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(actionTitle, action: action)
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(.horizontal, UfuqTheme.spacing)
        .padding(.vertical, UfuqTheme.compactSpacing)
        .background(UfuqTheme.surface)
    }

    private func dateTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private var mentionPrefix: String? {
        guard let at = draft.lastIndex(of: "@"),
              at == draft.startIndex || draft[draft.index(before: at)].isWhitespace else { return nil }
        let prefix = String(draft[draft.index(after: at)...])
        return prefix.contains(where: \.isWhitespace) ? nil : prefix
    }

    private func resetChat() {
        editing = nil
        deleting = nil
        showingReaders = nil
        showingInfo = false
        searching = false
        savedDraft = ""
        draft = ""
        query = ""
    }

    private func endEdit() {
        draft = savedDraft
        savedDraft = ""
        editing = nil
    }

    private func readers(_ message: ProjectMessage) -> [DiscussionMember] {
        viewModel.members.filter { person in
            guard let position = viewModel.receipts[person.id] else { return false }
            return message.wasRead(through: position)
        }
    }

    private var chatTitle: String {
        if let room {
            if room.isDirect {
                return viewModel.members.first { $0.id != authentication.account?.id }?.name ?? "Direct message"
            }
            return viewModel.liveRoom?.title ?? room.title
        }
        return viewModel.project?.title ?? "Project discussion"
    }

    @ToolbarContentBuilder private var chatToolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Button { composerFocused = false; showingInfo = true } label: {
                VStack(spacing: 1) {
                    Text(chatTitle).font(.headline).lineLimit(1).foregroundStyle(UfuqTheme.ink)
                    if let admin = viewModel.liveRoom?.adminID, admin == authentication.account?.id {
                        Text("Admin · \(viewModel.members.count) participants ›").font(.caption)
                    } else {
                        Text("\(viewModel.members.count) participants ›").font(.caption)
                    }
                }
            }
            .disabled(viewModel.project == nil)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                composerFocused = false
                searching.toggle()
                query = ""
            } label: {
                Label(searching ? "Close search" : "Search messages", systemImage: searching ? "xmark" : "magnifyingglass")
            }
        }
    }

    private var participantSheet: some View {
        NavigationStack {
            WorkspacePage(title: room?.isDirect == true ? "Chat info" : "Group info") {
                Text(chatTitle).font(.title2.bold())
                if room != nil { Text(viewModel.project?.title ?? "").foregroundStyle(UfuqTheme.secondaryText) }
                if let group = viewModel.liveRoom, !group.isDirect,
                   let project = viewModel.project, let uid = authentication.account?.id {
                    GroupRoomInfo(room: group, project: project, members: viewModel.members, uid: uid)
                } else {
                    ForEach(viewModel.members) { person in
                        ChatParticipantLabel(person: person, isMe: person.id == authentication.account?.id)
                    }
                }
                Text("Participants can see who has read their messages.").font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
            .toolbar { Button("Done") { showingInfo = false } }
        }.presentationDetents([.medium, .large])
    }

    private func sendDraft() {
        Task {
            if let editing, let validDraft {
                if await viewModel.change(editing, text: validDraft) { endEdit() }
                return
            }
            let submitted = draft
            if await viewModel.sendDraft(submitted), draft == submitted {
                draft = ""
                composerFocused = true
            }
        }
    }

    private func retryLoading() async {
        await viewModel.start(
            projectID: projectID,
            accountID: authentication.account?.id,
            role: authentication.role, room: room, interactive: true
        )
    }
}

private struct ProjectDiscussionEntry: Identifiable {
    enum Content {
        case date(String)
        case message(ProjectMessage, Bool, Bool)
    }

    let id: String
    let content: Content

    static func date(id: String, title: String) -> Self {
        Self(id: id, content: .date(title))
    }

}
