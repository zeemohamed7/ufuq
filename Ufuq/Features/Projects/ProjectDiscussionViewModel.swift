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
        return switch role {
        case .student:
            project.studentIDs.contains(accountID)
        case .supervisor:
            project.supervisorIDs.contains(accountID)
        case .industryPartner, .coordinator:
            false
        }
    }

    func start(projectID: String, accountID: String?, role: UserRole?) async {
        stop()
        guard let accountID, let role else {
            loadError = "Sign in with an assigned student or academic supervisor account to open this discussion."
            return
        }
        let sessionKey = "\(projectID)/\(accountID)/\(role.rawValue)"
        activeSessionKey = sessionKey
        self.accountID = accountID
        self.role = role
        isLoading = true
        loadError = nil

        do {
            let project = try await service.project(id: projectID)
            guard !Task.isCancelled, activeSessionKey == sessionKey else { return }
            let assigned = switch role {
            case .student: project.studentIDs.contains(accountID)
            case .supervisor: project.supervisorIDs.contains(accountID)
            case .industryPartner, .coordinator: false
            }
            guard assigned else { throw FirebaseProjectMessagingService.ServiceError.accessUnavailable }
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
        } catch {
            guard !Task.isCancelled, activeSessionKey == sessionKey else { return }
            loadError = error.localizedDescription
            isLoading = false
        }
    }

    func stop() {
        listener?.remove()
        listener = nil
        activeSessionKey = nil
        accountID = nil
        role = nil
        project = nil
        messages = []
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
              let project, activeSessionKey != nil else { return }
        isLoadingOlder = true
        olderError = nil
        defer { isLoadingOlder = false }
        do {
            let page = try await service.olderMessages(projectID: project.id, after: olderCursor)
            guard activeSessionKey != nil else { return }
            merge(page.messages)
            self.olderCursor = page.cursor
            canLoadMore = page.hasMore && !page.messages.isEmpty
            resolveNames(for: page.messages, sessionKey: activeSessionKey)
        } catch {
            guard activeSessionKey != nil else { return }
            olderError = error.localizedDescription
        }
    }

    func retryParticipantNames() {
        guard let sessionKey = activeSessionKey else { return }
        attemptedNameLookups = Set(studentNames.keys)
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
              let project, let accountID, let role,
              role == .student || role == .supervisor else { return false }
        isSending = true
        sendError = nil
        defer { isSending = false }
        do {
            try await service.send(projectID: project.id, messageID: messageID, senderID: accountID, text: text)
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
        let studentIDs = Set(messages.map(\.senderID))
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
}
