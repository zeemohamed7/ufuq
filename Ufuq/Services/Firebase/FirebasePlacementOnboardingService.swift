import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebasePlacementOnboardingService {
    private struct Acknowledgement: Decodable {
        let projectID: String
        let completedAt: Date
    }

    enum ServiceError: LocalizedError {
        case invalidAcknowledgement
        case placementNoLongerAvailable

        var errorDescription: String? {
            switch self {
            case .invalidAcknowledgement:
                "A placement acknowledgement is invalid. Contact your coordinator."
            case .placementNoLongerAvailable:
                "This placement is no longer active or assigned to your account. Refresh your projects."
            }
        }
    }

    func acknowledgedProjectIDs(uid: String) async throws -> Set<String> {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        let result = try await Firestore.firestore()
            .collection("users").document(uid)
            .collection("placementOnboarding")
            .getDocuments(source: .server)
        return try Set(result.documents.map { document in
            let acknowledgement = try document.data(as: Acknowledgement.self)
            guard acknowledgement.projectID == document.documentID else {
                throw ServiceError.invalidAcknowledgement
            }
            return acknowledgement.projectID
        })
    }

    func acknowledge(project: Project, uid: String) async throws {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard project.status == .active, project.studentIDs.contains(uid),
              project.id.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil,
              let currentUID = Auth.auth().currentUser?.uid, currentUID == uid else {
            throw ServiceError.placementNoLongerAvailable
        }

        let db = Firestore.firestore()
        let projectRef = db.collection("projects").document(project.id)
        let enrollmentRef = db.collection("studentEnrollments").document("\(uid)_\(project.cohortID)")
        let acknowledgementRef = db.collection("users").document(uid)
            .collection("placementOnboarding").document(project.id)
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let projectSnapshot = try transaction.getDocument(projectRef)
                guard let projectData = projectSnapshot.data(),
                      projectData["id"] as? String == project.id,
                      projectData["status"] as? String == ProjectStatus.active.rawValue,
                      let studentIDs = projectData["studentIDs"] as? [String],
                      studentIDs.contains(uid),
                      projectData["cohortID"] as? String == project.cohortID else {
                    throw Self.failure(.placementNoLongerAvailable)
                }

                let enrollmentSnapshot = try transaction.getDocument(enrollmentRef)
                guard enrollmentSnapshot.data()?["studentID"] as? String == uid,
                      enrollmentSnapshot.data()?["cohortID"] as? String == project.cohortID,
                      enrollmentSnapshot.data()?["status"] as? String == "active" else {
                    throw Self.failure(.placementNoLongerAvailable)
                }

                let existing = try transaction.getDocument(acknowledgementRef)
                if existing.exists {
                    let acknowledgement = try existing.data(as: Acknowledgement.self)
                    guard acknowledgement.projectID == project.id else {
                        throw Self.failure(.invalidAcknowledgement)
                    }
                    return nil
                }

                transaction.setData([
                    "projectID": project.id,
                    "completedAt": FieldValue.serverTimestamp()
                ], forDocument: acknowledgementRef)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    func opportunity(for project: Project, includeClosed: Bool = false) async throws -> Opportunity? {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard !project.opportunityID.isEmpty,
              !project.opportunityID.contains("/") else {
            return nil
        }

        do {
            let document = try await Firestore.firestore().collection("opportunities")
                .document(project.opportunityID).getDocument(source: .server)
            guard document.exists else { return nil }
            let opportunity = try document.data(as: Opportunity.self)
            guard opportunity.id == project.opportunityID,
                  opportunity.status == .published || (includeClosed && opportunity.status == .closed) else {
                return nil
            }
            return opportunity
        } catch let error as NSError where error.domain == FirestoreErrorDomain &&
            error.code == FirestoreErrorCode.permissionDenied.rawValue {
            return nil
        }
    }

    private nonisolated static func failure(_ error: ServiceError) -> NSError {
        NSError(domain: "PlacementOnboarding", code: 1,
                userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
    }
}
