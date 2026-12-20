import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebaseProjectMessagingService {
    nonisolated static let pageSize = 50

    struct MessagePage {
        let messages: [ProjectMessage]
        let cursor: DocumentSnapshot?
        let hasMore: Bool
    }

    enum ServiceError: LocalizedError {
        case invalidRecord
        case accessUnavailable
        case messageConflict

        var errorDescription: String? {
            switch self {
            case .invalidRecord:
                "A project or message record is invalid. Refresh and try again."
            case .accessUnavailable:
                "Your project discussion access is no longer available."
            case .messageConflict:
                "This message could not be retried safely. Start a new message."
            }
        }
    }

    func project(id: String) async throws -> Project {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard Self.validDocumentID(id) else { throw ServiceError.invalidRecord }
        let document = try await Firestore.firestore().collection("projects").document(id)
            .getDocument(source: .server)
        let project = try document.data(as: Project.self)
        guard project.id == document.documentID else { throw ServiceError.invalidRecord }
        return project
    }

    func listen(
        projectID: String,
        onChange: @escaping (Result<MessagePage, Error>) -> Void
    ) -> ListenerRegistration {
        messages(projectID: projectID)
            .order(by: "createdAt", descending: true)
            .limit(to: Self.pageSize)
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                if let error {
                    onChange(.failure(error))
                    return
                }
                guard let snapshot else {
                    onChange(.failure(ServiceError.invalidRecord))
                    return
                }
                guard !snapshot.metadata.isFromCache else { return }
                do {
                    onChange(.success(try Self.page(from: snapshot)))
                } catch {
                    onChange(.failure(error))
                }
            }
    }

    func latestMessages(projectID: String) async throws -> MessagePage {
        let snapshot = try await messages(projectID: projectID)
            .order(by: "createdAt", descending: true)
            .limit(to: Self.pageSize)
            .getDocuments(source: .server)
        return try Self.page(from: snapshot)
    }

    func olderMessages(projectID: String, after cursor: DocumentSnapshot) async throws -> MessagePage {
        let snapshot = try await messages(projectID: projectID)
            .order(by: "createdAt", descending: true)
            .start(afterDocument: cursor)
            .limit(to: Self.pageSize)
            .getDocuments(source: .server)
        return try Self.page(from: snapshot)
    }

    func studentDisplayName(projectID: String, studentID: String) async throws -> String? {
        guard Self.validDocumentID(projectID), Self.validDocumentID(studentID) else {
            throw ServiceError.invalidRecord
        }
        let document = try await Firestore.firestore().collection("projects").document(projectID)
            .collection("studentDisplay").document(studentID).getDocument(source: .server)
        guard document.exists else { return nil }
        let value = try document.data(as: StudentDisplay.self).displayName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("@") else { return nil }
        return value
    }

    func send(
        projectID: String,
        messageID: String,
        senderID: String,
        text: String
    ) async throws {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard Auth.auth().currentUser?.uid == senderID,
              Self.validDocumentID(projectID), Self.validDocumentID(messageID),
              let validText = ProjectMessage.validatedText(text), validText == text else {
            throw ServiceError.accessUnavailable
        }

        let reference = messages(projectID: projectID).document(messageID)
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let existing = try transaction.getDocument(reference)
                if existing.exists {
                    guard existing.get("id") as? String == messageID,
                          existing.get("senderID") as? String == senderID,
                          existing.get("text") as? String == validText else {
                        throw Self.failure(.messageConflict)
                    }
                    return nil
                }
                transaction.setData([
                    "id": messageID,
                    "senderID": senderID,
                    "text": validText,
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: reference)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    private func messages(projectID: String) -> CollectionReference {
        Firestore.firestore().collection("projects").document(projectID).collection("messages")
    }

    private nonisolated static func page(from snapshot: QuerySnapshot) throws -> MessagePage {
        let messages = try snapshot.documents.map { document -> ProjectMessage in
            let message = try document.data(as: ProjectMessage.self)
            guard message.id == document.documentID,
                  !message.senderID.isEmpty,
                  ProjectMessage.validatedText(message.text) == message.text else {
                throw ServiceError.invalidRecord
            }
            return message
        }
        return MessagePage(
            messages: messages,
            cursor: snapshot.documents.last,
            hasMore: snapshot.documents.count == pageSize
        )
    }

    private nonisolated static func validDocumentID(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil
    }

    private nonisolated static func failure(_ error: ServiceError) -> NSError {
        NSError(domain: "ProjectMessaging", code: 1,
                userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
    }
}
