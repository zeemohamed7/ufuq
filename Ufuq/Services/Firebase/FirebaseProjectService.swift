import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebaseProjectService {
    enum ReadError: LocalizedError {
        case invalidRecord
        var errorDescription: String? { "A project record is invalid. Contact your coordinator." }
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
}
