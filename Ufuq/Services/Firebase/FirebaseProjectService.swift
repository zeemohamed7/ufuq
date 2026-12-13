import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebaseProjectService {
    enum ReadError: LocalizedError {
        case invalidRecord
        case assignmentUnavailable
        case assignmentConflict
        var errorDescription: String? {
            switch self {
            case .invalidRecord:
                "A project record is invalid. Contact your coordinator."
            case .assignmentUnavailable:
                "Only an active academic supervisor assigned to this cohort can be added."
            case .assignmentConflict:
                "The project or supervisor assignment changed. Refresh and try again."
            }
        }
    }

    func projects(uid: String, role: UserRole) async throws -> [Project] {
        guard FirebaseBootstrap.status == .ready else { throw FirebaseAccountService.ServiceError.notConfigured }
        let field: String
        switch role {
        case .student: field = "studentIDs"
        case .supervisor: field = "supervisorIDs"
        case .industryPartner: field = "industryPartnerIDs"
        case .coordinator: field = "coordinatorIDs"
        }
        let result = try await Firestore.firestore().collection("projects")
            .whereField(field, arrayContains: uid).getDocuments(source: .server)
        return try result.documents.map { document in
            let project = try document.data(as: Project.self)
            guard project.id == document.documentID else { throw ReadError.invalidRecord }
            return project
        }.sorted { $0.createdAt > $1.createdAt }
    }

    func milestones(projectID: String, uid: String, role: UserRole) async throws -> [Milestone] {
        var query: Query = Firestore.firestore().collection("milestones").whereField("projectID", isEqualTo: projectID)
        if role == .student { query = query.whereField("studentID", isEqualTo: uid) }
        let result = try await query.getDocuments(source: .server)
        return try result.documents.map { document in
            let milestone = try document.data(as: Milestone.self)
            guard milestone.id == document.documentID, milestone.projectID == projectID else { throw ReadError.invalidRecord }
            return milestone
        }.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
    }

    func projects(cohortID: String) async throws -> [Project] {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        let result = try await Firestore.firestore().collection("projects")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)
        return try result.documents.map { document in
            let project = try document.data(as: Project.self)
            guard project.id == document.documentID, project.cohortID == cohortID else {
                throw ReadError.invalidRecord
            }
            return project
        }.sorted { $0.createdAt > $1.createdAt }
    }

    func setSupervisor(_ supervisorID: String, assigned: Bool, to projectID: String) async throws {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard let coordinatorID = Auth.auth().currentUser?.uid,
              projectID.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil,
              supervisorID.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let db = Firestore.firestore()
        let projectRef = db.collection("projects").document(projectID)
        let initialProject = try await projectRef.getDocument(source: .server)
        guard initialProject.exists,
              let cohortID = initialProject.data()?["cohortID"] as? String else {
            throw ReadError.invalidRecord
        }
        let cohortRef = db.collection("cohorts").document(cohortID)
        let accountRef = db.collection("users").document(supervisorID)
        let participationRef = db.collection("supervisorParticipations")
            .document("\(supervisorID)_\(cohortID)")
        let operationID = UUID().uuidString
        let operationRef = db.collection("projectSupervisorAssignmentOperations")
            .document(projectID).collection("actions").document(operationID)

        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let projectSnapshot = try transaction.getDocument(projectRef)
                guard projectSnapshot.exists, let project = projectSnapshot.data(),
                      project["id"] as? String == projectID,
                      project["status"] as? String == "active",
                      project["cohortID"] as? String == cohortID,
                      var supervisorIDs = project["supervisorIDs"] as? [String],
                      Set(supervisorIDs).count == supervisorIDs.count else {
                    throw Self.failure(.invalidRecord)
                }
                let alreadyAssigned = supervisorIDs.contains(supervisorID)
                guard alreadyAssigned != assigned else { return nil }

                if assigned {
                    let accountSnapshot = try transaction.getDocument(accountRef)
                    let cohortSnapshot = try transaction.getDocument(cohortRef)
                    let participationSnapshot = try transaction.getDocument(participationRef)
                    guard accountSnapshot.data()?["id"] as? String == supervisorID,
                          accountSnapshot.data()?["status"] as? String == "active",
                          (accountSnapshot.data()?["roles"] as? [String])?.contains("supervisor") == true,
                          cohortSnapshot.data()?["isActive"] as? Bool == true,
                          participationSnapshot.data()?["supervisorID"] as? String == supervisorID,
                          participationSnapshot.data()?["cohortID"] as? String == cohortID,
                          participationSnapshot.data()?["status"] as? String == "active" else {
                        throw Self.failure(.assignmentUnavailable)
                    }
                    supervisorIDs.append(supervisorID)
                } else {
                    supervisorIDs.removeAll { $0 == supervisorID }
                }

                let now = FieldValue.serverTimestamp()
                transaction.updateData([
                    "supervisorIDs": supervisorIDs,
                    "supervisorAssignmentOperationID": operationID,
                    "updatedAt": now
                ], forDocument: projectRef)
                transaction.setData([
                    "id": operationID,
                    "projectID": projectID,
                    "supervisorID": supervisorID,
                    "action": assigned ? "add" : "remove",
                    "actorID": coordinatorID,
                    "cohortID": cohortID,
                    "createdAt": now
                ], forDocument: operationRef)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    private nonisolated static func failure(_ error: ReadError) -> NSError {
        NSError(domain: "ProjectAssignment", code: 1,
                userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
    }
}
