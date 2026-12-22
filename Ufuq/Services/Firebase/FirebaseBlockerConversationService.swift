import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

struct BlockerConversation: Decodable, Identifiable {
    let id: String
    let studentID: String
    let coordinatorName: String
    let createdAt: Date
}

@MainActor
struct FirebaseBlockerConversationService {
    let projectID: String
    let blockerID: String

    private var conversations: CollectionReference {
        Firestore.firestore().collection("projects").document(projectID)
            .collection("blockers").document(blockerID).collection("conversations")
    }

    func report() async throws -> ProjectBlocker {
        let document = try await Firestore.firestore().collection("projects").document(projectID)
            .collection("blockers").document(blockerID).getDocument(source: .server)
        let report = try document.data(as: ProjectBlocker.self)
        guard report.id == document.documentID else { throw FirebaseProjectService.ReadError.invalidRecord }
        return report
    }

    func list() async throws -> [BlockerConversation] {
        let snapshot = try await conversations.getDocuments(source: .server)
        return try snapshot.documents.map { document in
            let item = try document.data(as: BlockerConversation.self)
            guard item.id == document.documentID else { throw FirebaseProjectService.ReadError.invalidRecord }
            return item
        }.sorted { $0.createdAt > $1.createdAt }
    }

    func listen(coordinatorID: String, onChange: @escaping (Result<[ProjectMessage], Error>) -> Void) -> ListenerRegistration {
        conversations.document(coordinatorID).collection("messages").order(by: "createdAt")
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                if let error { onChange(.failure(error)); return }
                guard let snapshot else {
                    onChange(.failure(FirebaseProjectService.ReadError.invalidRecord))
                    return
                }
                guard !snapshot.metadata.isFromCache else { return }
                do {
                    let messages = try snapshot.documents.map { document in
                        let message = try document.data(as: ProjectMessage.self)
                        guard message.id == document.documentID else { throw FirebaseProjectService.ReadError.invalidRecord }
                        return message
                    }
                    onChange(.success(messages))
                } catch {
                    onChange(.failure(error))
                }
            }
    }

    func send(id: String, text: String, uid: String, role: UserRole, studentID: String,
              coordinatorID: String) async throws {
        guard Auth.auth().currentUser?.uid == uid, ProjectMessage.validatedText(text) == text,
              (role == .coordinator && uid == coordinatorID) || (role == .student && uid == studentID) else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let db = Firestore.firestore()
        let conversation = conversations.document(coordinatorID)
        let message = conversation.collection("messages").document(id)
        let recipient = uid == coordinatorID ? studentID : coordinatorID
        let notification = db.collection("users").document(recipient).collection("notifications").document(id)
        let accountReference = db.collection("users").document(uid)
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let existing = try transaction.getDocument(message)
                if existing.exists {
                    guard existing.get("senderID") as? String == uid, existing.get("text") as? String == text else {
                        throw FirebaseProjectMessagingService.ServiceError.messageConflict
                    }
                    return nil
                }
                let current = try transaction.getDocument(conversation)
                if !current.exists {
                    guard role == .coordinator else { throw FirebaseProjectService.ReadError.assignmentUnavailable }
                    let account = try transaction.getDocument(accountReference)
                    let storedName = account.get("displayName") as? String ?? ""
                    let name = !storedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                        !storedName.contains("@") && storedName.count <= 120 ? storedName : "Coordinator"
                    transaction.setData(["id": coordinatorID, "studentID": studentID,
                                         "coordinatorName": name, "createdAt": FieldValue.serverTimestamp()],
                                        forDocument: conversation)
                }
                transaction.setData(["id": id, "senderID": uid, "text": text,
                                     "createdAt": FieldValue.serverTimestamp()], forDocument: message)
                transaction.setData([
                    "id": id, "recipientID": recipient, "title": "New private message",
                    "message": "You have a new private blocker message.", "destination": "blockerMessage",
                    "recordID": projectID, "blockerID": blockerID, "coordinatorID": coordinatorID,
                    "createdAt": FieldValue.serverTimestamp(), "readAt": NSNull()
                ], forDocument: notification)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }
}
