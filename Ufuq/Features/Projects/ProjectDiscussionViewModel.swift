import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class ProjectDiscussionViewModel {
    private(set) var project: Project?
    private(set) var messages: [ProjectMessage] = []
    private(set) var studentNames: [String: String] = [:]
    private(set) var membershipNames: [String: String] = [:]
    private var attemptedMembershipLookups: Set<String> = []
    private(set) var isLoading = false
    private(set) var isLoadingOlder = false
    private(set) var isSending = false
    private(set) var hasLoadedInitialPage = false
    private(set) var canLoadMore = false
    private(set) var accessRevoked = false
    private(set) var loadError: String?
    private(set) var olderError: String?
    private(set) var sendError: String?
    private(set) var namesError: String?
    private(set) var failedMessageID: String?
    private(set) var failedText: String?

    private(set) var liveRoom: ProjectRoom?
    private(set) var members: [DiscussionMember] = []
    private(set) var receipts: [String: MessageReadPosition] = [:]
    var actionError: String?
    private var receiptListeners: [ListenerRegistration] = []
    private var grantListener: ListenerRegistration?
    private var roomListener: ListenerRegistration?
    private var membershipListener: ListenerRegistration?
    var conversation: ChatConversationID {
        let id = project?.id ?? ""
        if let room = service.room { return .room(id, room) }
        return .project(id)
    }

    func change(_ message: ProjectMessage, text: String?) async -> Bool {
        guard let project, canSend, message.membershipEvent == nil, message.senderID == accountID, message.deletedAt == nil,
              !isSending, let key = activeSessionKey else { return false }
        isSending = true
        defer { isSending = false }
        do {
            let saved = try await service.change(project: project.id, message: message, text: text,
                                                 mentions: mentionIDs(in: text ?? ""))
            guard key == activeSessionKey else { return false }
            merge([saved])
            return true
        } catch {
            actionError = "Couldn’t update this message. Please try again."
            return false
        }
    }

    private func mentionIDs(in text: String) -> [String] {
        let names = Dictionary(grouping: members, by: \.name)
        return members.filter { person in
            guard person.id != accountID, names[person.name]?.count == 1 else { return false }
            let token = "@" + person.name
            return text.ranges(of: token).contains { range in
                let before = text[..<range.lowerBound].last
                let after = text[range.upperBound...].first
                return (before == nil || before?.isWhitespace == true) &&
                    (after == nil || after?.isWhitespace == true || after?.isPunctuation == true) &&
                    !members.contains { $0.name.count > person.name.count && text[range.lowerBound...].hasPrefix("@" + $0.name) }
            }
        }.prefix(20).map(\.id)
    }

    private func watchMembers(_ project: Project, key: String) async {
        let ids = service.room?.memberIDs
        var roster = await DiscussionMember.roster(project, ids: ids)
        if let coordinator = service.room?.coordinatorID, ids?.contains(coordinator) == true {
            roster.append(DiscussionMember(id: coordinator, name: service.room?.coordinatorName ?? "Coordinator", role: "Coordinator"))
        }
        guard activeSessionKey == key, ids == service.room?.memberIDs, !Task.isCancelled else { return }
        members = roster
        membershipNames.merge(Dictionary(uniqueKeysWithValues: roster.map { ($0.id, $0.name) })) { _, new in new }
        receipts = [:]
        receiptListeners.forEach { $0.remove() }
        receiptListeners = roster.filter { $0.id != accountID }.map { member in
            conversation.readState(uid: member.id).addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, _ in
                Task { @MainActor in
                    guard let self, self.activeSessionKey == key else { return }
                    guard let snapshot, !snapshot.metadata.isFromCache else {
                        self.receipts[member.id] = nil
                        return
                    }
                    self.receipts[member.id] = try? FirebaseChatReadService.position(snapshot)
                }
            }
        }
    }

    private let service = FirebaseProjectMessagingService()
    private var listener: ListenerRegistration?
    private var olderCursor: DocumentSnapshot?
    private var activeSessionKey: String?
    private var accountID: String?
    private var role: UserRole?
    private var attemptedNameLookups: Set<String> = []

    var latestMessageID: String? { messages.last?.id }
    var latestSenderID: String? { messages.last?.senderID }

    var canSend: Bool {
        guard let project, project.status == .active,
              hasLoadedInitialPage, !accessRevoked,
              let accountID, let role else { return false }
        if service.room != nil && members.count < 2 { return false }
        return isAssigned(project: project, accountID: accountID, role: role)
    }

    func start(projectID: String, accountID: String?, role: UserRole?, room: ProjectRoom? = nil, interactive: Bool = false) async {
        stop()
        service.room = room
        liveRoom = room
        guard let accountID, let role else {
            loadError = "Sign in with an assigned project participant account to open this discussion."
            return
        }
        let sessionKey = UUID().uuidString
        activeSessionKey = sessionKey
        self.accountID = accountID
        self.role = role
        isLoading = true
        loadError = nil

        do {
            let project = try await service.project(id: projectID)
            guard !Task.isCancelled, activeSessionKey == sessionKey else { return }
            guard isAssigned(project: project, accountID: accountID, role: role) else {
                throw FirebaseProjectMessagingService.ServiceError.accessUnavailable
            }
            self.project = project

            let page = try await service.latestMessages(projectID: projectID)
            guard !Task.isCancelled, activeSessionKey == sessionKey else { return }
            merge(page.messages)
            olderCursor = page.cursor
            canLoadMore = page.hasMore
            hasLoadedInitialPage = true
            isLoading = false
            resolveNames(for: page.messages, sessionKey: sessionKey)

            listener = service.listen(projectID: projectID) { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self, self.activeSessionKey == sessionKey else { return }
                    self.receive(result, sessionKey: sessionKey)
                }
            }
            grantListener = observeChatGrant(uid: accountID, role: role, cohort: project.cohortID) { [weak self] in
                guard let self, self.activeSessionKey == sessionKey else { return }
                self.stop()
                self.accessRevoked = true
                self.loadError = "This chat is no longer available."
            }
            if interactive {
                if let room, !room.isDirect {
                    roomListener = ProjectRoom.collection(projectID).document(room.id)
                        .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, _ in
                            Task { @MainActor in
                                guard let self, self.activeSessionKey == sessionKey,
                                      snapshot?.metadata.isFromCache != true,
                                      snapshot?.metadata.hasPendingWrites != true else { return }
                                guard let snapshot, let updated = ProjectRoom.decode(snapshot, uid: accountID) else {
                                    self.stop()
                                    self.accessRevoked = true
                                    self.loadError = "You no longer have access to this group."
                                    return
                                }
                                let rosterChanged = self.service.room?.memberIDs != updated.memberIDs
                                self.service.room = updated
                                self.liveRoom = updated
                                guard rosterChanged, let project = self.project else { return }
                                self.members.removeAll { !updated.memberIDs.contains($0.id) }
                                await self.watchMembers(project, key: sessionKey)
                            }
                        }
                }
                membershipListener = Firestore.firestore().collection("projects").document(projectID)
                    .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
                        Task { @MainActor in
                            guard let self, self.activeSessionKey == sessionKey else { return }
                            if snapshot?.metadata.isFromCache == true { return }
                            guard error == nil, let current = try? snapshot?.data(as: Project.self),
                                  current.id == projectID,
                                  self.isAssigned(project: current, accountID: accountID, role: role) else {
                                self.stop()
                                self.accessRevoked = true
                                self.loadError = "This chat is no longer available."
                                return
                            }
                            self.project = current
                            await self.watchMembers(current, key: sessionKey)
                        }
                    }
            }
        } catch {
            guard !Task.isCancelled, activeSessionKey == sessionKey else { return }
            loadError = error.localizedDescription
            isLoading = false
        }
    }

    func stop() {
        grantListener?.remove()
        grantListener = nil
        roomListener?.remove()
        roomListener = nil
        liveRoom = nil
        membershipListener?.remove()
        membershipListener = nil
        receiptListeners.forEach { $0.remove() }
        receiptListeners = []
        members = []
        receipts = [:]
        actionError = nil
        listener?.remove()
        listener = nil
        activeSessionKey = nil
        accountID = nil
        role = nil
        project = nil
        messages = []
        membershipNames = [:]
        attemptedMembershipLookups = []
        studentNames = [:]
        attemptedNameLookups = []
        olderCursor = nil
        isLoading = false
        isLoadingOlder = false
        isSending = false
        hasLoadedInitialPage = false
        canLoadMore = false
        accessRevoked = false
        loadError = nil
        olderError = nil
        sendError = nil
        namesError = nil
        failedMessageID = nil
        failedText = nil
    }

    func loadOlder() async {
        guard !isLoadingOlder, canLoadMore, let olderCursor,
              let project, let key = activeSessionKey else { return }
        isLoadingOlder = true
        olderError = nil
        defer { isLoadingOlder = false }
        do {
            let page = try await service.olderMessages(projectID: project.id, after: olderCursor)
            guard activeSessionKey == key else { return }
            merge(page.messages)
            self.olderCursor = page.cursor
            canLoadMore = page.hasMore && !page.messages.isEmpty
            resolveNames(for: page.messages, sessionKey: activeSessionKey)
        } catch {
            guard activeSessionKey == key else { return }
            olderError = error.localizedDescription
        }
    }

    func retryParticipantNames() {
        guard let sessionKey = activeSessionKey else { return }
        attemptedNameLookups = Set(studentNames.keys)
        attemptedMembershipLookups = Set(membershipNames.keys)
        namesError = nil
        resolveNames(for: messages, sessionKey: sessionKey)
    }

    func sendDraft(_ value: String) async -> Bool {
        guard let text = ProjectMessage.validatedText(value) else {
            sendError = "Enter a message up to \(ProjectMessage.maximumLength) characters."
            return false
        }
        let messageID = failedText == text ? failedMessageID ?? UUID().uuidString : UUID().uuidString
        return await send(text, messageID: messageID)
    }

    func retryFailedMessage() async -> Bool {
        guard let failedText, let failedMessageID else { return false }
        return await send(failedText, messageID: failedMessageID)
    }

    private func send(_ text: String, messageID: String) async -> Bool {
        guard !isSending, canSend,
              let project, let accountID else { return false }
        isSending = true
        sendError = nil
        defer { isSending = false }
        do {
            try await service.send(projectID: project.id, messageID: messageID, senderID: accountID, text: text, mentions: mentionIDs(in: text))
            if activeSessionKey != nil {
                failedMessageID = nil
                failedText = nil
            }
            return true
        } catch {
            guard activeSessionKey != nil else { return false }
            failedMessageID = messageID
            failedText = text
            if Self.isPermissionDenied(error) {
                accessRevoked = true
                sendError = FirebaseProjectMessagingService.ServiceError.accessUnavailable.localizedDescription
            } else {
                sendError = error.localizedDescription
            }
            return false
        }
    }

    private func receive(
        _ result: Result<FirebaseProjectMessagingService.MessagePage, Error>,
        sessionKey: String
    ) {
        switch result {
        case .success(let page):
            merge(page.messages)
            if !hasLoadedInitialPage {
                olderCursor = page.cursor
                canLoadMore = page.hasMore
                hasLoadedInitialPage = true
            }
            resolveNames(for: page.messages, sessionKey: sessionKey)
        case .failure(let error):
            listener?.remove()
            listener = nil
            if Self.isPermissionDenied(error) {
                stop()
                accessRevoked = true
                loadError = FirebaseProjectMessagingService.ServiceError.accessUnavailable.localizedDescription
            } else {
                loadError = error.localizedDescription
            }
        }
    }

    private func merge(_ newMessages: [ProjectMessage]) {
        var merged = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
        for message in newMessages { merged[message.id] = message }
        messages = merged.values.sorted { left, right in
            switch (left.createdAt, right.createdAt) {
            case let (leftDate?, rightDate?):
                if leftDate == rightDate { return left.id < right.id }
                return leftDate < rightDate
            case (nil, .some):
                return false
            case (.some, nil):
                return true
            case (nil, nil):
                return left.id < right.id
            }
        }
    }

    private func resolveNames(for messages: [ProjectMessage], sessionKey: String?) {
        guard let project, let sessionKey else { return }
        let subjects = Set(messages.compactMap { $0.membershipEvent?.subjectID })
            .subtracting(membershipNames.keys).subtracting(attemptedMembershipLookups)
        if !subjects.isEmpty {
            attemptedMembershipLookups.formUnion(subjects)
            Task { @MainActor [weak self] in
                let roster = await DiscussionMember.roster(project, ids: Array(subjects))
                guard let self, self.activeSessionKey == sessionKey, !Task.isCancelled else { return }
                self.membershipNames.merge(Dictionary(uniqueKeysWithValues: roster.map { ($0.id, $0.name) })) { _, new in new }
            }
        }
        let studentIDs = Set(messages.map(\.senderID) + messages.compactMap { $0.membershipEvent?.subjectID })
            .intersection(project.studentIDs)
            .subtracting(attemptedNameLookups)
        guard !studentIDs.isEmpty else { return }
        attemptedNameLookups.formUnion(studentIDs)
        Task { @MainActor [weak self] in
            guard let self else { return }
            for studentID in studentIDs {
                guard self.activeSessionKey == sessionKey else { return }
                do {
                    if let name = try await self.service.studentDisplayName(
                        projectID: project.id, studentID: studentID
                    ) {
                        self.studentNames[studentID] = name
                    }
                } catch {
                    guard self.activeSessionKey == sessionKey else { return }
                    self.namesError = "Some participant names could not be loaded."
                }
            }
        }
    }

    private nonisolated static func isPermissionDenied(_ error: Error) -> Bool {
        let firestoreError = error as NSError
        return firestoreError.domain == FirestoreErrorDomain &&
            firestoreError.code == FirestoreErrorCode.permissionDenied.rawValue
    }

    private func isAssigned(project: Project, accountID: String, role: UserRole) -> Bool {
        switch role {
        case .student: project.studentIDs.contains(accountID)
        case .supervisor: project.supervisorIDs.contains(accountID)
        case .industryPartner: project.industryPartnerIDs.contains(accountID)
        case .coordinator: service.room?.coordinatorID == accountID && service.room?.memberIDs.contains(accountID) == true
        }
    }
}
