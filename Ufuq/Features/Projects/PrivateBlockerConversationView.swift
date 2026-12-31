import FirebaseFirestore
import SwiftUI
import UfuqModels

struct PrivateBlockerConversationsView: View {
    let projectID: String
    let blockerID: String
    @State private var conversations: [BlockerConversation] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if loading {
                    UfuqPageLoadingView("Loading conversations…").frame(maxWidth: .infinity)
                } else if let error {
                    ContentUnavailableView("Couldn’t load conversations", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                    Button("Try again") { Task { await load() } }.buttonStyle(UfuqPrimaryButtonStyle())
                } else if conversations.isEmpty {
                    ContentUnavailableView("No messages yet", systemImage: "bubble.left",
                                           description: Text("A coordinator can start a private conversation about this blocker."))
                } else {
                    ForEach(conversations) { conversation in
                        NavigationLink {
                            PrivateBlockerConversationView(projectID: projectID, blockerID: blockerID,
                                                           coordinatorID: conversation.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(conversation.coordinatorName).font(.headline)
                                    Text("Started \(conversation.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(UfuqTheme.secondaryText)
                            }
                            .padding(UfuqTheme.spacing)
                            .ufuqGlass(radius: UfuqTheme.radius)
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(UfuqTheme.spacing)
        }
        .background { WorkspaceBackground() }
        .navigationTitle("Private messages").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            conversations = try await FirebaseBlockerConversationService(projectID: projectID, blockerID: blockerID).list()
        } catch {
            self.error = "Check your connection and project access, then try again."
        }
    }
}

struct PrivateBlockerConversationView: View {
    let projectID: String
    let blockerID: String
    let coordinatorID: String
    @Environment(AuthenticatedSession.self) private var session
    @Environment(ChatInboxStore.self) private var inbox: ChatInboxStore?
    @Environment(\.scenePhase) private var scenePhase
    @State private var project: Project?
    @State private var report: ProjectBlocker?
    @State private var messages: [ProjectMessage] = []
    @State private var listener: ListenerRegistration?
    @State private var loading = true
    @State private var ready = false
    @State private var sending = false
    @State private var loadError: String?
    @State private var sendError: String?
    @State private var readError: String?
    @State private var draft = ""
    @State private var retryID = UUID().uuidString
    @State private var retryText = ""
    @State private var generation = UUID()

    private var service: FirebaseBlockerConversationService {
        .init(projectID: projectID, blockerID: blockerID)
    }
    private var key: String {
        "\(projectID)/\(blockerID)/\(coordinatorID)/\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")"
    }
    private var canSend: Bool {
        ready && project?.status == .active && !sending && ProjectMessage.validatedText(draft) != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Label("Private: only you and the other participant can see these messages.", systemImage: "lock")
                .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(UfuqTheme.spacing)
            if let readError {
                UfuqFeedback(kind: .warning, message: readError) { markRead() }
                .padding(.horizontal, UfuqTheme.spacing)
            }
            if loading {
                UfuqPageLoadingView("Loading messages…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError {
                VStack {
                    ContentUnavailableView("Couldn’t load messages", systemImage: "exclamationmark.triangle",
                                           description: Text(loadError))
                    Button("Try again") { Task { await start() } }.buttonStyle(UfuqPrimaryButtonStyle())
                        .padding(.horizontal, UfuqTheme.spacing)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if messages.isEmpty {
                ContentUnavailableView("No messages yet", systemImage: "bubble.left",
                                       description: Text("Start a private conversation about this blocker."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                PrivateMessageList(messages: messages, uid: session.account?.id)
            }
            if ready && project?.status == .active {
                composer
            } else if ready {
                Text("This project is closed. Messages are read-only.")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText).padding()
            }
        }
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle("Private messages").navigationBarTitleDisplayMode(.inline)
        .task(id: key) { await start() }
        .onChange(of: messages.last) { markRead() }
        .onChange(of: scenePhase) { markRead() }
        .onDisappear { generation = UUID(); listener?.remove(); listener = nil }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let sendError { Text(sendError).font(.footnote).foregroundStyle(UfuqTheme.destructive) }
            MessageComposerRow(sending: sending, canSend: canSend, send: { Task { await send() } }) {
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...5).padding(12).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .padding(.vertical, UfuqTheme.compactSpacing)
    }

    private func start() async {
        listener?.remove()
        listener = nil
        let token = UUID()
        generation = token
        loading = true
        ready = false
        loadError = nil
        messages = []
        guard let uid = session.account?.id, let role = session.role,
              role == .student || (role == .coordinator && uid == coordinatorID) else {
            loading = false
            loadError = "Your access to this conversation is unavailable."
            return
        }
        do {
            let current = try await FirebaseProjectMessagingService().project(id: projectID)
            let blocker = try await service.report()
            guard !Task.isCancelled, generation == token else { return }
            guard blocker.isEscalated, current.studentIDs.contains(blocker.studentID),
                  role != .student || blocker.studentID == uid else {
                throw FirebaseProjectService.ReadError.assignmentUnavailable
            }
            project = current
            report = blocker
            listener = service.listen(coordinatorID: coordinatorID) { result in
                Task { @MainActor in
                    guard generation == token else { return }
                    loading = false
                    switch result {
                    case .success(let value):
                        messages = value
                        ready = true
                        loadError = nil
                    case .failure:
                        ready = false
                        loadError = "Check your connection and conversation access, then try again."
                    }
                }
            }
        } catch {
            guard !Task.isCancelled, generation == token else { return }
            loading = false
            loadError = "Check your connection and conversation access, then try again."
        }
    }

    private func send() async {
        guard canSend, let uid = session.account?.id, let role = session.role,
              let report, let text = ProjectMessage.validatedText(draft) else { return }
        if retryText != text { retryID = UUID().uuidString; retryText = text }
        sending = true
        sendError = nil
        defer { sending = false }
        do {
            try await service.send(id: retryID, text: text, uid: uid, role: role, studentID: report.studentID,
                                   coordinatorID: coordinatorID)
            if ProjectMessage.validatedText(draft) == text { draft = "" }
            retryID = UUID().uuidString
            retryText = ""
        } catch {
            sendError = "Couldn’t send the message. Check your connection and try again."
        }
    }

    private func markRead() {
        guard scenePhase == .active, ready, let uid = session.account?.id,
              let message = messages.last, message.createdAt != nil else { return }
        let conversation = ChatConversationID.blocker(projectID: projectID, blockerID: blockerID,
                                                      coordinatorID: coordinatorID)
        Task {
            do {
                try await FirebaseChatReadService().markRead(conversation, uid: uid, messageID: message.id)
                inbox?.confirmRead(conversation, uid: uid, through: message)
                guard session.account?.id == uid else { return }
                readError = nil
            } catch {
                guard session.account?.id == uid else { return }
                readError = "Couldn’t update the read status."
            }
        }
    }
}

struct PrivateMessageList: View {
    let messages: [ProjectMessage]
    let uid: String?
    var names: [String: String] = [:]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: UfuqTheme.contentSpacing) {
                    ForEach(messages) { message in
                        let own = message.senderID == uid
                        HStack {
                            if own { Spacer(minLength: 40) }
                            VStack(alignment: .leading, spacing: 4) {
                                if !own, let name = names[message.senderID] { Text(name).font(.caption.bold()).foregroundStyle(UfuqTheme.action) }
                                Text(message.text).textSelection(.enabled)
                                if let date = message.createdAt {
                                    Text(date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                                }
                            }
                            .padding(UfuqTheme.contentSpacing)
                            .background(own ? UfuqTheme.action.opacity(0.25) : UfuqTheme.surface,
                                        in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                            if !own { Spacer(minLength: 40) }
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(UfuqTheme.spacing)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: messages.last?.id) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }
}
