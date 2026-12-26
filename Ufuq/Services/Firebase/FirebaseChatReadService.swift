import FirebaseFirestore
import Foundation
import UfuqModels

struct AcademicChat: Hashable {
    let studentID: String
    let supervisorID: String
    let cohort: String

    var enrollment: FirebaseFirestore.DocumentReference {
        Firestore.firestore().collection("studentEnrollments").document("\(studentID)_\(cohort)")
    }

    var thread: FirebaseFirestore.DocumentReference {
        enrollment.collection("supervisorChats").document(supervisorID)
    }

    @MainActor static func contacts(uid: String, role: UserRole) async throws -> [(AcademicChat, DiscussionMember)] {
        if role == .supervisor {
            let roster = try await FirebaseAcademicAccessService().supervisedStudents(uid: uid)
            return roster.flatMap { id, student in
                student.cohortIDs.sorted().map { cohort in
                    (AcademicChat(studentID: id, supervisorID: uid, cohort: cohort),
                     DiscussionMember(id: id, name: student.name, role: "Student"))
                }
            }
        }
        guard role == .student else { return [] }
        let docs = try await Firestore.firestore().collection("studentEnrollments")
            .whereField("studentID", isEqualTo: uid).getDocuments(source: .server)
        return docs.documents.compactMap { doc in
            guard doc.get("status") as? String == "active",
                  let cohort = doc.get("cohortID") as? String,
                  let sid = doc.get("academicSupervisorID") as? String, !sid.isEmpty,
                  let name = doc.get("academicSupervisorName") as? String else { return nil }
            return (AcademicChat(studentID: uid, supervisorID: sid, cohort: cohort),
                    DiscussionMember(id: sid, name: name, role: "Supervisor"))
        }
    }
}

enum ChatConversationID: Hashable {
    case academic(AcademicChat)
    case project(String)
    case room(String, ProjectRoom)
    case blocker(projectID: String, blockerID: String, coordinatorID: String)

    // Stable across changes to the room roster. Length prefixes separate compound IDs.
    var preferenceKey: String {
        switch self {
        case .academic(let chat): return "academic_\(chat.supervisorID.utf8.count)_\(chat.supervisorID)\(chat.studentID)_\(chat.cohort)"
        case .project(let project): return "project_\(project)"
        case .room(let project, let room): return "room_\(project.utf8.count)_\(project)\(room.id)"
        case .blocker(let project, let blocker, let coordinator):
            return "blocker_\(project.utf8.count)_\(blocker.utf8.count)_\(project)\(blocker)\(coordinator)"
        }
    }

    var messages: CollectionReference {
        let db = Firestore.firestore()
        switch self {
        case .academic(let chat): return chat.thread.collection("messages")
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
        case .academic(let chat): return chat.thread.collection("readStates").document(uid)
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
