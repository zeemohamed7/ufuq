import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebasePartnerRegistrationService {
    func register(_ draft: PartnerRegistrationDraft, password: String) async throws -> IndustryPartnerRegistration {
        guard FirebaseBootstrap.status == .ready else { throw FirebaseAccountService.ServiceError.notConfigured }
        if let message = draft.validationMessage { throw failure(message) }
        let email = draft.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let user: User
        if let current = Auth.auth().currentUser {
            guard current.email?.lowercased() == email else { throw failure("Sign out before registering a different email address.") }
            user = current // Retry a failed Firestore save without creating another Auth account.
        } else {
            user = try await Auth.auth().createUser(withEmail: email, password: password).user
        }
        let reference = Firestore.firestore().collection("industryPartnerRegistrations").document(user.uid)
        let existing = try await reference.getDocument(source: .server)
        if existing.exists { return try existing.data(as: IndustryPartnerRegistration.self) }
        let clean: (String) -> String = { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let verifiedEmail = user.email else { throw failure("Your account email is unavailable. Sign in again.") }
        try await reference.setData([
            "id": user.uid, "contactName": clean(draft.contactName), "email": verifiedEmail,
            "organizationName": clean(draft.organizationName), "jobTitle": clean(draft.jobTitle),
            "phone": clean(draft.phone), "website": clean(draft.website),
            "organizationDescription": clean(draft.organizationDescription), "status": "pending",
            "createdAt": FieldValue.serverTimestamp(), "updatedAt": FieldValue.serverTimestamp()
        ])
        return try await reference.getDocument(source: .server).data(as: IndustryPartnerRegistration.self)
    }

    func sendVerification() async throws {
        guard let user = Auth.auth().currentUser else { throw failure("Sign in again to verify your email.") }
        if user.isEmailVerified { try await refreshIdentity() }
        else { try await user.sendEmailVerification() }
    }

    func refreshIdentity() async throws {
        guard let user = Auth.auth().currentUser else { throw failure("Sign in again to check your registration.") }
        try await user.reload()
        let token = try await user.getIDTokenResult(forcingRefresh: true)
        guard Auth.auth().currentUser?.uid == user.uid else { throw failure("Sign in again to check your registration.") }
        if token.claims["email_verified"] as? Bool == true {
            let reference = Firestore.firestore().collection("industryPartnerRegistrations").document(user.uid)
            let saved = try await reference.getDocument(source: .server)
            if saved.exists, saved.data()?["status"] as? String == "pending", saved.data()?["emailVerifiedAt"] as? Timestamp == nil {
                // Firestore accepts this only with a verified-email Auth token matching the request.
                try await reference.updateData(["emailVerifiedAt": FieldValue.serverTimestamp(), "updatedAt": FieldValue.serverTimestamp()])
            }
        }
    }

    func pendingRequests() async throws -> [IndustryPartnerRegistration] {
        let result = try await Firestore.firestore().collection("industryPartnerRegistrations")
            .whereField("status", isEqualTo: "pending").getDocuments(source: .server)
        return try result.documents.map { document in
            let request = try document.data(as: IndustryPartnerRegistration.self)
            guard request.id == document.documentID else { throw failure("A registration has invalid identity metadata.") }
            return request
        }.filter(\.isReadyForReview).sorted { $0.createdAt < $1.createdAt }
    }

    func allRegistrations() async throws -> [IndustryPartnerRegistration] {
        let result = try await Firestore.firestore().collection("industryPartnerRegistrations")
            .getDocuments(source: .server)
        return try result.documents.map { document in
            let request = try document.data(as: IndustryPartnerRegistration.self)
            guard request.id == document.documentID else { throw failure("A registration has invalid identity metadata.") }
            return request
        }.sorted { $0.createdAt < $1.createdAt }
    }

    func getRegistration(id: String) async throws -> IndustryPartnerRegistration {
        let result = try await Firestore.firestore().collection("industryPartnerRegistrations").document(id)
            .getDocument(source: .server).data(as: IndustryPartnerRegistration.self)
        guard result.id == id else { throw failure("The registration has invalid identity metadata.") }
        return result
    }

    func updatePending(_ original: IndustryPartnerRegistration, draft: PartnerRegistrationDraft) async throws -> IndustryPartnerRegistration {
        if let message = draft.validationMessage { throw failure(message) }
        guard Auth.auth().currentUser?.uid == original.id, draft.email == original.email else {
            throw failure("Sign in again to edit your registration.")
        }
        let clean: (String) -> String = { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let fields: [String: String] = [
            "contactName": clean(draft.contactName), "organizationName": clean(draft.organizationName),
            "jobTitle": clean(draft.jobTitle), "phone": clean(draft.phone),
            "website": clean(draft.website), "organizationDescription": clean(draft.organizationDescription)
        ]
        let reference = Firestore.firestore().collection("industryPartnerRegistrations").document(original.id)
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                // Approval or another edit must not be overwritten by an older form.
                let current = try transaction.getDocument(reference).data(as: IndustryPartnerRegistration.self)
                guard current.id == original.id, current.status == .pending, current.updatedAt == original.updatedAt else {
                    throw NSError(domain: "PartnerRegistration", code: 5, userInfo: [NSLocalizedDescriptionKey: "Your registration changed or was reviewed. Check its status and reopen it before editing."])
                }
                var update: [String: Any] = fields
                update["updatedAt"] = FieldValue.serverTimestamp()
                transaction.updateData(update, forDocument: reference)
                return nil
            } catch { errorPointer?.pointee = error as NSError; return nil }
        }
        do { return try await getRegistration(id: original.id) }
        catch { throw failure("Your changes were saved, but could not be refreshed. Check registration status before editing again.") }
    }

    func review(id: String, expectedUpdatedAt: Date, approve: Bool, reason: String) async throws -> IndustryPartnerRegistration {
        guard let actorID = Auth.auth().currentUser?.uid, actorID != id else {
            throw failure("An active coordinator account is required.")
        }
        let reviewReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard reason.count <= 1000, approve || !reviewReason.isEmpty else {
            throw failure("Enter a rejection reason within 1,000 characters.")
        }
        let status = approve ? "approved" : "rejected"
        let db = Firestore.firestore()
        let requestRef = db.collection("industryPartnerRegistrations").document(id)
        let actorRef = db.collection("users").document(actorID)
        let auditRef = db.collection("industryPartnerRegistrationReviews").document(id)
        let userRef = db.collection("users").document(id)
        let profileRef = db.collection("industryPartnerProfiles").document(id)
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let actor = try transaction.getDocument(actorRef).data(as: UserAccount.self)
                let registration = try transaction.getDocument(requestRef).data(as: IndustryPartnerRegistration.self)
                guard actor.id == actorID, actor.status == .active, actor.roles.contains(.coordinator), registration.id == id else {
                    throw NSError(domain: "PartnerRegistration", code: 2, userInfo: [NSLocalizedDescriptionKey: "Coordinator access has changed."])
                }
                if registration.status.rawValue == status {
                    let audit = try transaction.getDocument(auditRef).data()
                    guard audit?["registrationID"] as? String == id, audit?["status"] as? String == status,
                          audit?["actorID"] as? String == registration.reviewedBy else {
                        throw NSError(domain: "PartnerRegistration", code: 3, userInfo: [NSLocalizedDescriptionKey: "Refresh this registration before trying again."])
                    }
                    return nil
                }
                guard registration.status == .pending, registration.updatedAt == expectedUpdatedAt,
                      !approve || registration.isReadyForReview else {
                    throw NSError(domain: "PartnerRegistration", code: 4, userInfo: [NSLocalizedDescriptionKey: "The registration changed or its email is not verified. Refresh before reviewing."])
                }
                transaction.updateData([
                    "status": status, "reviewedBy": actorID, "reviewedAt": FieldValue.serverTimestamp(),
                    "updatedAt": FieldValue.serverTimestamp(), "rejectionReason": approve ? NSNull() : reviewReason as Any
                ], forDocument: requestRef)
                if approve {
                    transaction.setData([
                        "id": id, "displayName": registration.contactName, "email": registration.email,
                        "roles": ["industryPartner"], "status": "active",
                        "createdAt": FieldValue.serverTimestamp(), "updatedAt": FieldValue.serverTimestamp()
                    ], forDocument: userRef)
                    transaction.setData([
                        "id": id, "organizationName": registration.organizationName, "jobTitle": registration.jobTitle,
                        "phone": registration.phone, "website": registration.website,
                        "organizationDescription": registration.organizationDescription,
                        "createdAt": FieldValue.serverTimestamp(), "updatedAt": FieldValue.serverTimestamp()
                    ], forDocument: profileRef)
                }
                transaction.setData([
                    "id": id, "registrationID": id, "actorID": actorID, "status": status,
                    "reason": approve ? NSNull() : reviewReason as Any, "createdAt": FieldValue.serverTimestamp()
                ], forDocument: auditRef)
                return nil
            } catch { errorPointer?.pointee = error as NSError; return nil }
        }
        do {
            return try await Firestore.firestore().collection("industryPartnerRegistrations").document(id)
                .getDocument(source: .server).data(as: IndustryPartnerRegistration.self)
        } catch {
            throw failure("The review was saved, but could not be refreshed. Return to registrations and refresh.")
        }
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "PartnerRegistration", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
