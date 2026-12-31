import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebaseProjectMessagingService {
    var room: ProjectRoom?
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
        text: String,
        mentions: [String]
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
                var fields: [String: Any] = [
                    "id": messageID,
                    "senderID": senderID,
                    "text": validText,
                    "createdAt": FieldValue.serverTimestamp()
                ]
                if !mentions.isEmpty { fields["mentionIDs"] = mentions }
                transaction.setData(fields, forDocument: reference)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    private func messages(projectID: String) -> CollectionReference {
        if let room { return ChatConversationID.room(projectID, room).messages }
        return ChatConversationID.project(projectID).messages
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

struct ProjectRoom: Identifiable, Hashable, Sendable {
    let id: String
    let memberIDs: [String]
    let title: String
    var coordinatorID: String? = nil
    var coordinatorName: String? = nil
    var adminID: String? = nil
    var isDirect: Bool { id.hasPrefix("dm_") }

    static func collection(_ project: String) -> CollectionReference {
        Firestore.firestore().collection("projects").document(project).collection("rooms")
    }

    static func load(project: String, uid: String) async throws -> [Self] {
        let docs = try await collection(project).whereField("memberIDs", arrayContains: uid)
            .getDocuments(source: .server)
        return docs.documents.compactMap { decode($0, uid: uid) }
    }

    static func decode(_ doc: DocumentSnapshot, uid: String) -> Self? {
        guard let members = doc.get("memberIDs") as? [String], members.contains(uid),
              let title = doc.get("title") as? String else { return nil }
        return Self(id: doc.documentID, memberIDs: members, title: title,
                    coordinatorID: doc.get("coordinatorID") as? String,
                    coordinatorName: doc.get("coordinatorName") as? String,
                    adminID: doc.get("adminID") as? String)
    }

    enum Edit {
        case rename(String), add(String), addCoordinator(String), remove(String), transfer(String)
    }

    func update(projectID: String, edit: Edit) async throws {
        guard !isDirect, let adminID, Auth.auth().currentUser?.uid == adminID else {
            throw FirebaseProjectMessagingService.ServiceError.accessUnavailable
        }
        let ref = Self.collection(projectID).document(id)
        switch edit {
        case .rename(let title):
            try await ref.updateData(["title": title.trimmingCharacters(in: .whitespacesAndNewlines)])
        case .transfer(let uid):
            try await ref.updateData(["adminID": uid])
        case .add(let uid):
            try await changeMembership(projectID: projectID, subjectID: uid, adding: true)
        case .addCoordinator(let uid):
            try await changeMembership(projectID: projectID, subjectID: uid, adding: true, coordinator: true)
        case .remove(let uid):
            try await changeMembership(projectID: projectID, subjectID: uid, adding: false)
        }
    }

    func leave(projectID: String) async throws {
        guard let uid = Auth.auth().currentUser?.uid, !isDirect else {
            throw FirebaseProjectMessagingService.ServiceError.accessUnavailable
        }
        try await changeMembership(projectID: projectID, subjectID: uid, adding: false)
    }

    private func changeMembership(projectID: String, subjectID: String, adding: Bool, coordinator: Bool = false) async throws {
        guard let actor = Auth.auth().currentUser?.uid, !isDirect else {
            throw FirebaseProjectMessagingService.ServiceError.accessUnavailable
        }
        let ref = Self.collection(projectID).document(id)
        _ = try await Firestore.firestore().runTransaction { transaction, errorPointer in
            do {
                let before = try transaction.getDocument(ref)
                guard let members = before.get("memberIDs") as? [String], members.contains(actor),
                      adding ? !members.contains(subjectID) : members.contains(subjectID) else {
                    throw FirebaseProjectMessagingService.ServiceError.accessUnavailable
                }
                let revision = (before.get("membershipRevision") as? Int ?? 0) + 1
                let eventID = "membership_\(revision)"
                let after = adding ? members + [subjectID] : members.filter { $0 != subjectID }
                var fields: [String: Any] = ["memberIDs": after, "membershipRevision": revision]
                if coordinator {
                    fields["coordinatorID"] = subjectID
                    fields["coordinatorName"] = DiscussionMember.coordinatorLabel
                }
                transaction.updateData(fields, forDocument: ref)
                transaction.setData([
                    "id": eventID, "senderID": actor,
                    "text": adding ? "Member added" : "Member removed",
                    "createdAt": FieldValue.serverTimestamp(),
                    "membershipEvent": ["kind": adding ? "added" : "removed", "subjectID": subjectID]
                ], forDocument: ref.collection("messages").document(eventID))
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    static func open(project: String, members: Set<String>, title: String, coordinator: UserAccount? = nil, invitedCoordinator: String? = nil) async throws -> Self {
        let ids = members.sorted()
        guard (2...20).contains(ids.count) else { throw FirebaseProjectMessagingService.ServiceError.invalidRecord }
        guard let creator = Auth.auth().currentUser?.uid, members.contains(creator) else {
            throw FirebaseProjectMessagingService.ServiceError.accessUnavailable
        }
        let direct = ids.count == 2
        let key = direct ? "dm_\(ids[0].count)_\(ids.joined())" : "group_\(UUID().uuidString)"
        let ref = collection(project).document(key)
        let name = direct ? "" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let room = Self(id: key, memberIDs: ids, title: name, coordinatorID: coordinator?.id ?? invitedCoordinator,
                        coordinatorName: coordinator?.displayName ?? invitedCoordinator.map { _ in DiscussionMember.coordinatorLabel }, adminID: direct ? nil : creator)
        var fields: [String: Any] = ["memberIDs": ids, "title": name, "createdAt": FieldValue.serverTimestamp()]
        if !direct { fields["adminID"] = creator }
        if let id = room.coordinatorID, let label = room.coordinatorName {
            fields["coordinatorID"] = id
            fields["coordinatorName"] = label
        }
        do {
            try await ref.setData(fields)
        } catch {
            // Direct threads have a stable ID and immutable membership.
            guard direct, let existing = try? await ref.getDocument(source: .server),
                  existing.get("memberIDs") as? [String] == ids else { throw error }
        }
        return room
    }
}

struct DiscussionMember: Identifiable {
    let id: String
    let name: String
    let role: String

    static let coordinatorLabel = "Cohort coordinator"

    @MainActor static func coordinatorCandidate(for project: Project) async throws -> Self? {
        let id: String?
        if let assigned = project.coordinatorIDs.first {
            id = assigned
        } else {
            id = try await AcademicChat.coordinator(for: project.cohortID)
        }
        guard let id, !id.isEmpty else { return nil }
        return Self(id: id, name: coordinatorLabel, role: "Coordinator")
    }

    @MainActor static func roster(_ project: Project, ids: [String]? = nil) async -> [Self] {
        let service = FirebaseProjectMessagingService()
        let all = project.studentIDs + project.supervisorIDs + project.industryPartnerIDs
        let selected = Set(ids ?? all)
        var result: [Self] = []
        for id in all where selected.contains(id) && !Task.isCancelled {
            let role: String
            var name: String?
            if project.studentIDs.contains(id) {
                role = "Student"
                name = try? await service.studentDisplayName(projectID: project.id, studentID: id)
            } else if project.supervisorIDs.contains(id) {
                role = "Supervisor"
                name = project.supervisorDisplayName(for: id)
            } else {
                role = "Industry partner"
                let savedName = project.industryPartnerOrganizationName?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let savedName, !savedName.isEmpty, !savedName.contains("@") {
                    name = savedName
                } else if let opportunity = try? await FirebasePlacementOnboardingService()
                    .opportunity(for: project, includeClosed: true),
                    opportunity.publisherID == id {
                    name = opportunity.organizationName
                } else if id == Auth.auth().currentUser?.uid {
                    let account = try? await Firestore.firestore().collection("users").document(id)
                        .getDocument(source: .server)
                    name = account?.get("displayName") as? String
                } else {
                    let identity = try? await Firestore.firestore().collection("participantNames").document(id)
                        .getDocument(source: .server)
                    name = identity?.get("displayName") as? String
                }
            }
            let label = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            result.append(Self(id: id, name: label.isEmpty || label.contains("@") ? role : label, role: role))
        }
        return result
    }
}

extension FirebaseProjectMessagingService {
    func change(project: String, message: ProjectMessage, text: String?, mentions: [String]) async throws -> ProjectMessage {
        guard message.membershipEvent == nil else { throw ServiceError.accessUnavailable }
        let ref = messages(projectID: project).document(message.id)
        var update: [String: Any] = ["text": text ?? "Message deleted", "editedAt": FieldValue.serverTimestamp(),
                                     "mentionIDs": FieldValue.delete()]
        if text == nil { update["deletedAt"] = FieldValue.serverTimestamp() }
        else if !mentions.isEmpty { update["mentionIDs"] = mentions }
        try await ref.updateData(update)
        return try await ref.getDocument(source: .server).data(as: ProjectMessage.self)
    }
}

// A message listener alone may not signal a change to a separate cohort grant.
@MainActor
func observeChatGrant(uid: String, role: UserRole, cohort: String,
                      revoked: @escaping @MainActor @Sendable () -> Void) -> ListenerRegistration? {
    if role == .coordinator {
        return Firestore.firestore().collection("coordinatorAccess").document(uid)
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                if snapshot?.metadata.isFromCache == true { return }
                if error != nil || (snapshot?.get("cohortIDs") as? [String])?.contains(cohort) != true {
                    Task { @MainActor in revoked() }
                }
            }
    }
    guard role == .student || role == .supervisor else { return nil }
    let student = role == .student
    return Firestore.firestore().collection(student ? "studentEnrollments" : "supervisorParticipations")
        .document("\(uid)_\(cohort)").addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
            if snapshot?.metadata.isFromCache == true { return }
            guard error == nil, let snapshot,
                  snapshot.get(student ? "studentID" : "supervisorID") as? String == uid,
                  snapshot.get("cohortID") as? String == cohort,
                  snapshot.get("status") as? String == "active" else {
                Task { @MainActor in revoked() }
                return
            }
        }
}
