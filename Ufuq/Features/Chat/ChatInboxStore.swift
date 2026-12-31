import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

struct ChatInboxRow: Identifiable {
    let id: ChatConversationID
    let title: String
    let projectTitle: String
    let isPrivate: Bool
    let message: ProjectMessage?
    let unreadCount: Int
    let mentioned: Bool
    let archived: Bool
    var photoUserID: String? = nil
}

@MainActor
@Observable
final class ChatInboxStore {
    private struct Conversation {
        let id: ChatConversationID
        let cohort: String
        let title: String
        let projectTitle: String
        let isPrivate: Bool
        var photoUserID: String? = nil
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
    private struct Preference {
        let archived: Bool
        let hiddenAt: Date?
    }
    private var preferences: [String: Preference] = [:]
    private var preferenceListener: ListenerRegistration?
    private var preferencesReady = false
    private(set) var updating: Set<String> = []
    var actionError: String?

    private func preferenceCollection(_ uid: String) -> CollectionReference {
        Firestore.firestore().collection("users").document(uid).collection("chatPreferences")
    }

    private func watchPreferences(_ uid: String) {
        let token = generation
        preferenceListener = preferenceCollection(uid).addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, _ in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                guard let snapshot else {
                    self.preferenceListener?.remove()
                    self.preferenceListener = nil
                    self.actionError = "Couldn’t sync your archived and hidden chats. Pull down to retry."
                    return
                }
                guard !snapshot.metadata.isFromCache, !snapshot.metadata.hasPendingWrites else { return }
                self.preferences = Dictionary(uniqueKeysWithValues: snapshot.documents.map { document in
                    (document.documentID, Preference(archived: document.get("archived") as? Bool == true,
                                                      hiddenAt: (document.get("hiddenAt") as? Timestamp)?.dateValue()))
                })
                self.preferencesReady = true
                self.updateRows(uid: uid)
            }
        }
    }

    enum InboxAction { case archive, restore, hide, leave }

    func perform(_ action: InboxAction, on id: ChatConversationID) async {
        let key = id.preferenceKey
        guard let uid, feeds[id] != nil, updating.insert(key).inserted else { return }
        let token = generation
        defer { if token == generation { updating.remove(key) } }
        do {
            let preference = preferenceCollection(uid).document(key)
            switch action {
            case .archive, .restore:
                try await preference.setData(["archived": action == .archive], merge: true)
            case .hide:
                guard case .room = id else { return }
                try await preference.setData(["archived": false, "hiddenAt": FieldValue.serverTimestamp()])
            case .leave:
                guard case .room(let project, let room) = id, !room.isDirect else { return }
                try await room.leave(projectID: project)
                guard token == generation else { return }
                for current in Array(feeds.keys) where current.preferenceKey == key {
                    removeFeed(current)
                }
                updateRows(uid: uid)
            }
        } catch {
            guard token == generation else { return }
            if action == .leave, case .room(_, let room) = id,
               room.adminID == uid, room.memberIDs.count > 1,
               (error as NSError).code == FirestoreErrorCode.permissionDenied.rawValue {
                actionError = "Transfer admin to another member in Group info before leaving."
            } else {
                actionError = "Couldn’t update this conversation. Check your connection and try again."
            }
        }
    }

    func academicMessages(_ chat: AcademicChat, accountID: String) -> [ProjectMessage]? {
        guard uid == accountID else { return nil }
        return feeds[.academic(chat)]?.messages
    }

    func academicTitle(_ chat: AcademicChat) -> String {
        feeds[.academic(chat)]?.conversation.title ?? "Academic supervision"
    }

    // Apply a confirmed write immediately, without waiting for the Firestore listener.
    func confirmRead(_ id: ChatConversationID, uid: String, through message: ProjectMessage) {
        guard self.uid == uid, let date = message.createdAt, let feed = feeds[id] else { return }
        let position = MessageReadPosition(createdAt: date, messageID: message.id)
        guard feed.readPosition.map({ $0 < position }) ?? true else { return }
        feeds[id]?.readPosition = position
        updateRows(uid: uid)
    }

    var chatAlerts: [ChatInboxRow] {
        rows.filter { row in
            if case .blocker = row.id { return false }
            return row.unreadCount > 0
        }
    }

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
        preferenceListener?.remove()
        preferenceListener = nil
        preferencesReady = false
        preferences = [:]
        updating = []
        actionError = nil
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
        if preferenceListener == nil { watchPreferences(uid) }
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
        do {
            for (chat, peer) in try await AcademicChat.contacts(uid: uid, role: role) {
                result.append(Conversation(id: .academic(chat), cohort: chat.cohort, title: peer.name,
                                           projectTitle: "Academic supervision", isPrivate: true))
            }
        } catch { hadErrors = true }
        if role != .industryPartner {
            do {
                for (chat, title) in try await AcademicChat.groups(uid: uid) {
                    result.append(Conversation(id: .academic(chat), cohort: chat.cohort, title: title,
                                               projectTitle: "Academic support group", isPrivate: true))
                }
            } catch { hadErrors = true }
        }
        for project in projects {
            try Task.checkCancellation()
            if role != .coordinator {
                result.append(Conversation(id: .project(project.id), cohort: project.cohortID, title: project.title,
                                           projectTitle: project.title, isPrivate: false))
            }
            do {
                let rooms = try await ProjectRoom.load(project: project.id, uid: uid)
                let peers = rooms.filter(\.isDirect).flatMap(\.memberIDs).filter { $0 != uid }
                let roster = await DiscussionMember.roster(project, ids: peers)
                for room in rooms {
                    let name = room.coordinatorID != nil && room.coordinatorID != uid
                        ? room.coordinatorName : roster.first { room.memberIDs.contains($0.id) }?.name
                    result.append(Conversation(id: .room(project.id, room),
                        cohort: project.cohortID, title: room.isDirect ? (name ?? "Former member") : room.title,
                        projectTitle: project.title, isPrivate: room.isDirect))
                }
            } catch {
                try Task.checkCancellation()
                hadErrors = true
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
                                cohort: project.cohortID, title: conversation.coordinatorName, projectTitle: project.title, isPrivate: true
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
                            cohort: project.cohortID, title: name ?? "Student", projectTitle: project.title, isPrivate: true,
                            photoUserID: report.studentID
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
                    let position = try FirebaseChatReadService.position(snapshot)
                    if let current = self.feeds[conversation.id]?.readPosition,
                       position.map({ $0 < current }) ?? true { return }
                    self.feeds[conversation.id]?.readPosition = position
                    self.updateRows(uid: uid)
                } catch {
                    self.remove(conversation.id, uid: uid)
                }
            }
        }
        var registrations = [messageListener, markerListener]
        if case .academic(let chat) = conversation.id {
            if chat.groupID != nil {
                registrations.append(chat.thread.addSnapshotListener { [weak self] snapshot, _ in
                    Task { @MainActor in
                        guard let self, self.feeds[conversation.id]?.token == feedToken,
                              snapshot?.metadata.isFromCache != true else { return }
                        if let title = snapshot?.get("title") as? String {
                            self.feeds[conversation.id]?.conversation = Conversation(id: conversation.id, cohort: chat.cohort,
                                title: title, projectTitle: conversation.projectTitle, isPrivate: true)
                        } else { self.removeFeed(conversation.id) }
                        self.updateRows(uid: uid)
                    }
                })
            }
            registrations.append(chat.enrollment.addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, _ in
                Task { @MainActor in
                    guard let self, self.feeds[conversation.id]?.token == feedToken,
                          snapshot?.metadata.isFromCache != true else { return }
                    guard snapshot?.get("academicSupervisorID") as? String == chat.supervisorID,
                          snapshot?.get("studentID") as? String == chat.studentID,
                          snapshot?.get("status") as? String == "active" else {
                        self.removeFeed(conversation.id)
                        self.updateRows(uid: uid)
                        return
                    }
                }
            })
        }
        if let role, let access = observeChatGrant(uid: uid, role: role, cohort: conversation.cohort, revoked: { [weak self] in
            guard let self, self.feeds[conversation.id]?.token == feedToken else { return }
            self.remove(conversation.id, uid: uid)
        }) { registrations.append(access) }
        if case .room(let project, let room) = conversation.id, !room.isDirect {
            let membership = ProjectRoom.collection(project).document(room.id)
                .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, _ in
                    Task { @MainActor in
                        guard let self, self.feeds[conversation.id]?.token == feedToken,
                              snapshot?.metadata.isFromCache != true,
                              snapshot?.metadata.hasPendingWrites != true else { return }
                        guard let snapshot, let updated = ProjectRoom.decode(snapshot, uid: uid) else {
                            self.removeFeed(conversation.id)
                            self.updateRows(uid: uid)
                            return
                        }
                        self.feeds[conversation.id]?.conversation = Conversation(
                            id: .room(project, updated), cohort: conversation.cohort, title: updated.title,
                            projectTitle: conversation.projectTitle, isPrivate: false)
                        self.updateRows(uid: uid)
                    }
                }
            registrations.append(membership)
        }
        listeners[conversation.id] = registrations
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
        if updating.contains(conversation.preferenceKey) { updateRows(uid: uid); return }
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
        guard preferencesReady else { return }
        rows = feeds.values.compactMap { feed in
            let preference = preferences[feed.conversation.id.preferenceKey]
            let latest = feed.messages.last
            if let cutoff = preference?.hiddenAt, latest?.isNewer(thanDeletion: cutoff) != true { return nil }
            if latest == nil {
                switch feed.conversation.id {
                case .room(_, let room) where !room.isDirect: break
                case .academic(let chat) where chat.groupID != nil: break
                default: return nil
                }
            }
            let unread = feed.messages.filter {
                $0.isNewer(thanDeletion: preference?.hiddenAt) &&
                    $0.isUnread(by: uid, after: feed.readPosition)
            }
            return ChatInboxRow(id: feed.conversation.id, title: feed.conversation.title,
                                projectTitle: feed.conversation.projectTitle,
                                isPrivate: feed.conversation.isPrivate, message: latest,
                                unreadCount: unread.count,
                                mentioned: unread.contains { $0.mentionIDs?.contains(uid) == true },
                                archived: preference?.archived == true, photoUserID: feed.conversation.photoUserID)
        }.sorted {
            let left = $0.message?.createdAt ?? .distantPast
            let right = $1.message?.createdAt ?? .distantPast
            return left == right ? ($0.message?.id ?? $0.title) > ($1.message?.id ?? $1.title) : left > right
        }
    }
}
