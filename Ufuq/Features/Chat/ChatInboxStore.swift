import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

struct ChatInboxRow: Identifiable {
    let id: ChatConversationID
    let title: String
    let projectTitle: String
    let isPrivate: Bool
    let message: ProjectMessage
    let unreadCount: Int
}

@MainActor
@Observable
final class ChatInboxStore {
    private struct Conversation {
        let id: ChatConversationID
        let title: String
        let projectTitle: String
        let isPrivate: Bool
    }

    private struct Feed {
        let token: UUID
        var conversation: Conversation
        var messages: [ProjectMessage]
        var readPosition: MessageReadPosition?
    }

    private(set) var rows: [ChatInboxRow] = []
    private(set) var loading = false
    private(set) var error: String?
    private var feeds: [ChatConversationID: Feed] = [:]
    private var listeners: [ChatConversationID: [ListenerRegistration]] = [:]
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var uid: String?
    private var role: UserRole?
    private var refreshing = false

    var unreadCount: Int { rows.reduce(0) { $0 + $1.unreadCount } }

    func start(uid: String, role: UserRole) {
        stop()
        self.uid = uid
        self.role = role
        task = Task {
            while !Task.isCancelled {
                await refresh()
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    break
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        generation = UUID()
        clearFeeds()
        uid = nil
        role = nil
        loading = false
        error = nil
        refreshing = false
    }

    func refresh() async {
        guard let uid, let role, !refreshing else { return }
        let token = generation
        refreshing = true
        loading = true
        error = nil
        defer {
            if generation == token {
                refreshing = false
                loading = false
            }
        }
        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: role)
            let discovery = try await discover(projects: projects, uid: uid, role: role)
            let conversations = discovery.conversations
            guard generation == token, !Task.isCancelled else { return }
            if discovery.hadErrors {
                error = "Some conversations couldn’t be loaded. Check access and try again."
            }
            let current = Set(conversations.map(\.id))
            for id in Array(feeds.keys) where !current.contains(id) {
                removeFeed(id)
            }
            updateRows(uid: uid)
            for conversation in conversations {
                try Task.checkCancellation()
                guard generation == token else { return }
                if feeds[conversation.id] != nil {
                    feeds[conversation.id]?.conversation = conversation
                    continue
                }
                do {
                    try await subscribe(conversation, uid: uid, token: token)
                } catch {
                    guard generation == token, !Task.isCancelled else { return }
                    self.error = "Some conversations couldn’t be loaded. Check access and try again."
                }
                updateRows(uid: uid)
            }
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            clearFeeds()
            self.error = "Couldn’t load conversations. Check your connection and try again."
        }
    }

    private func discover(projects: [Project], uid: String, role: UserRole) async throws
        -> (conversations: [Conversation], hadErrors: Bool) {
        var result: [Conversation] = []
        var hadErrors = false
        for project in projects {
            try Task.checkCancellation()
            if role != .coordinator {
                result.append(Conversation(id: .project(project.id), title: project.title,
                                           projectTitle: project.title, isPrivate: false))
            }
            guard role == .student || role == .coordinator else { continue }
            let reports: [ProjectBlocker]
            do {
                reports = try await FirebaseProjectBlockerService(projectID: project.id)
                    .load(studentID: role == .student ? uid : nil, escalatedOnly: true)
            } catch {
                try Task.checkCancellation()
                hadErrors = true
                continue
            }
            for report in reports {
                do {
                    let service = FirebaseBlockerConversationService(projectID: project.id, blockerID: report.id)
                    if role == .student {
                        for conversation in try await service.list() {
                            result.append(Conversation(
                                id: .blocker(projectID: project.id, blockerID: report.id, coordinatorID: conversation.id),
                                title: conversation.coordinatorName, projectTitle: project.title, isPrivate: true
                            ))
                        }
                    } else {
                        let reference = Firestore.firestore().collection("projects").document(project.id)
                            .collection("blockers").document(report.id).collection("conversations").document(uid)
                        let document = try await reference.getDocument(source: .server)
                        guard document.exists else { continue }
                        let conversation = try document.data(as: BlockerConversation.self)
                        guard conversation.id == uid, conversation.studentID == report.studentID else {
                            throw FirebaseProjectService.ReadError.invalidRecord
                        }
                        let name = try await FirebaseProjectMessagingService()
                            .studentDisplayName(projectID: project.id, studentID: report.studentID)
                        result.append(Conversation(
                            id: .blocker(projectID: project.id, blockerID: report.id, coordinatorID: uid),
                            title: name ?? "Student", projectTitle: project.title, isPrivate: true
                        ))
                    }
                } catch {
                    try Task.checkCancellation()
                    hadErrors = true
                }
            }
        }
        return (result, hadErrors)
    }

    private func subscribe(_ conversation: Conversation, uid: String, token: UUID) async throws {
        let messages = try await conversation.id.messages.order(by: "createdAt").getDocuments(source: .server)
        let decoded = try decode(messages.documents)
        let reference = conversation.id.readState(uid: uid)
        var marker = try await reference.getDocument(source: .server)
        if case .project(let projectID) = conversation.id {
            let legacy = UserDefaults.standard.double(forKey: DiscussionReadState.key(projectID: projectID, accountID: uid))
            if legacy > 0,
               let lastRead = decoded.last(where: { ($0.createdAt?.timeIntervalSince1970 ?? .infinity) <= legacy }),
               let date = lastRead.createdAt {
                let legacyPosition = MessageReadPosition(createdAt: date, messageID: lastRead.id)
                let savedPosition = try FirebaseChatReadService.position(marker)
                if savedPosition.map({ legacyPosition > $0 }) ?? true {
                    try await FirebaseChatReadService().markRead(conversation.id, uid: uid, messageID: lastRead.id)
                    marker = try await reference.getDocument(source: .server)
                }
            }
        }
        guard generation == token, !Task.isCancelled else { return }
        let feedToken = UUID()
        feeds[conversation.id] = Feed(token: feedToken, conversation: conversation, messages: decoded,
                                      readPosition: try FirebaseChatReadService.position(marker))
        updateRows(uid: uid)
        let messageListener = conversation.id.messages.order(by: "createdAt")
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token,
                          self.feeds[conversation.id]?.token == feedToken else { return }
                    guard error == nil, let snapshot else {
                        self.remove(conversation.id, uid: uid)
                        return
                    }
                    guard !snapshot.metadata.isFromCache else { return }
                    do {
                        self.feeds[conversation.id]?.messages = try self.decode(snapshot.documents)
                        self.updateRows(uid: uid)
                    } catch {
                        self.remove(conversation.id, uid: uid)
                    }
                }
            }
        let markerListener = reference.addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token,
                      self.feeds[conversation.id]?.token == feedToken else { return }
                guard error == nil, let snapshot else {
                    self.remove(conversation.id, uid: uid)
                    return
                }
                guard !snapshot.metadata.isFromCache else { return }
                do {
                    self.feeds[conversation.id]?.readPosition = try FirebaseChatReadService.position(snapshot)
                    self.updateRows(uid: uid)
                } catch {
                    self.remove(conversation.id, uid: uid)
                }
            }
        }
        listeners[conversation.id] = [messageListener, markerListener]
    }

    private func decode(_ documents: [QueryDocumentSnapshot]) throws -> [ProjectMessage] {
        try documents.compactMap { document in
            guard !document.metadata.hasPendingWrites else { return nil }
            let message = try document.data(as: ProjectMessage.self)
            guard message.id == document.documentID, message.createdAt != nil else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return message
        }.sorted {
            guard let left = $0.createdAt, let right = $1.createdAt else { return $0.id < $1.id }
            return left == right ? $0.id < $1.id : left < right
        }
    }

    private func remove(_ conversation: ChatConversationID, uid: String) {
        removeFeed(conversation)
        error = "Some conversations are unavailable. Check your access and try again."
        updateRows(uid: uid)
    }

    private func removeFeed(_ conversation: ChatConversationID) {
        listeners.removeValue(forKey: conversation)?.forEach { $0.remove() }
        feeds.removeValue(forKey: conversation)
    }

    private func clearFeeds() {
        listeners.values.flatMap { $0 }.forEach { $0.remove() }
        listeners = [:]
        feeds = [:]
        rows = []
    }

    private func updateRows(uid: String) {
        rows = feeds.values.compactMap { feed in
            guard let latest = feed.messages.last else { return nil }
            return ChatInboxRow(id: feed.conversation.id, title: feed.conversation.title,
                                projectTitle: feed.conversation.projectTitle,
                                isPrivate: feed.conversation.isPrivate, message: latest,
                                unreadCount: feed.messages.filter {
                                    $0.isUnread(by: uid, after: feed.readPosition)
                                }.count)
        }.sorted {
            let left = $0.message.createdAt ?? .distantPast
            let right = $1.message.createdAt ?? .distantPast
            return left == right ? $0.message.id > $1.message.id : left > right
        }
    }
}
