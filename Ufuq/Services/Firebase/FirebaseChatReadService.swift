import FirebaseFirestore
import Foundation
import UfuqModels

enum ChatConversationID: Hashable {
    case project(String)
    case room(String, ProjectRoom)
    case blocker(projectID: String, blockerID: String, coordinatorID: String)

    // Stable across changes to the room roster. Length prefixes separate compound IDs.
    var preferenceKey: String {
        switch self {
        case .project(let project): return "project_\(project)"
        case .room(let project, let room): return "room_\(project.utf8.count)_\(project)\(room.id)"
        case .blocker(let project, let blocker, let coordinator):
            return "blocker_\(project.utf8.count)_\(blocker.utf8.count)_\(project)\(blocker)\(coordinator)"
        }
    }

    var messages: CollectionReference {
        let db = Firestore.firestore()
        switch self {
        case .project(let projectID):
            return db.collection("projects").document(projectID).collection("messages")
        case .room(let projectID, let room):
            return ProjectRoom.collection(projectID).document(room.id).collection("messages")
        case .blocker(let projectID, let blockerID, let coordinatorID):
            return db.collection("projects").document(projectID).collection("blockers").document(blockerID)
                .collection("conversations").document(coordinatorID).collection("messages")
        }
    }

    func readState(uid: String) -> FirebaseFirestore.DocumentReference {
        let db = Firestore.firestore()
        switch self {
        case .project(let projectID):
            return db.collection("projects").document(projectID).collection("messageReadStates").document(uid)
        case .room(let projectID, let room):
            return ProjectRoom.collection(projectID).document(room.id).collection("messageReadStates").document(uid)
        case .blocker(let projectID, let blockerID, let coordinatorID):
            return db.collection("projects").document(projectID).collection("blockers").document(blockerID)
                .collection("conversations").document(coordinatorID).collection("readStates").document(uid)
        }
    }
}

@MainActor
struct FirebaseChatReadService {
    func markRead(_ conversation: ChatConversationID, uid: String, messageID: String) async throws {
        let message = conversation.messages.document(messageID)
        let readState = conversation.readState(uid: uid)
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let messageSnapshot = try transaction.getDocument(message)
                guard let date = messageSnapshot.get("createdAt") as? Timestamp,
                      messageSnapshot.get("id") as? String == messageID else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                let existing = try transaction.getDocument(readState)
                if let previous = existing.get("createdAt") as? Timestamp,
                   let previousID = existing.get("messageID") as? String,
                   previous.dateValue() > date.dateValue() ||
                    (previous == date && previousID >= messageID) {
                    return nil
                }
                transaction.setData(["createdAt": date, "messageID": messageID], forDocument: readState)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    static func position(_ snapshot: DocumentSnapshot) throws -> MessageReadPosition? {
        guard snapshot.exists else { return nil }
        guard let timestamp = snapshot.get("createdAt") as? Timestamp,
              let messageID = snapshot.get("messageID") as? String, !messageID.isEmpty else {
            throw FirebaseProjectService.ReadError.invalidRecord
        }
        return MessageReadPosition(createdAt: timestamp.dateValue(), messageID: messageID)
    }
}
