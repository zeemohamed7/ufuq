import FirebaseFirestore
import Foundation

/// Organisation details an industry partner entered when they registered.
struct PartnerOrganization: Equatable {
    var organizationName = ""
    var jobTitle = ""
    var phone = ""
    var website = ""
    var organizationDescription = ""
}

/// Profile reads and writes for the supervisor and industry-partner roles.
enum RoleProfileService {

    static func loadPartner(uid: String) async throws -> PartnerOrganization {
        let snapshot = try await Firestore.firestore().collection("industryPartnerProfiles")
            .document(uid).getDocument(source: .server)
        guard let data = snapshot.data() else { return PartnerOrganization() }
        return PartnerOrganization(
            organizationName: data["organizationName"] as? String ?? "",
            jobTitle: data["jobTitle"] as? String ?? "",
            phone: data["phone"] as? String ?? "",
            website: data["website"] as? String ?? "",
            organizationDescription: data["organizationDescription"] as? String ?? ""
        )
    }

    /// Saves the contact name and organisation details together, or not at all.
    static func savePartner(uid: String, displayName: String,
                            organization: PartnerOrganization) async throws {
        let db = Firestore.firestore()
        let batch = db.batch()
        batch.updateData([
            "displayName": displayName,
            "updatedAt": FieldValue.serverTimestamp()
        ], forDocument: db.collection("users").document(uid))
        batch.updateData([
            "organizationName": organization.organizationName,
            "jobTitle": organization.jobTitle,
            "phone": organization.phone,
            "website": organization.website,
            "organizationDescription": organization.organizationDescription,
            "updatedAt": FieldValue.serverTimestamp()
        ], forDocument: db.collection("industryPartnerProfiles").document(uid))
        try await batch.commit()
    }

    /// The "About me" text on a supervisor's account.
    static func saveIntroduction(uid: String, text: String) async throws {
        try await Firestore.firestore().collection("users").document(uid).updateData([
            "introduction": text,
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }

    /// Short, plain message for a failed save.
    static func message(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == FirestoreErrorDomain {
            switch nsError.code {
            case FirestoreErrorCode.permissionDenied.rawValue:
                return "Your account isn't allowed to save these changes yet. Contact your coordinator."
            case FirestoreErrorCode.unavailable.rawValue, FirestoreErrorCode.deadlineExceeded.rawValue:
                return "We can't reach the server. Check your internet connection and try again."
            default: break
            }
        }
        return "We couldn't save your changes. Please try again."
    }
}
