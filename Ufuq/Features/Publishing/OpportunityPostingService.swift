import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class OpportunityPostingService {
    nonisolated private func failure(_ message: String) -> NSError {
        NSError(domain: "OpportunityPosting", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func authorize(_ uid: String) throws {
        guard FirebaseBootstrap.status == .ready else { throw FirebaseAccountService.ServiceError.notConfigured }
        guard Auth.auth().currentUser?.uid == uid else { throw failure("Sign in again to manage opportunities.") }
    }

    func organizationName(uid: String) async throws -> String? {
        try authorize(uid)
        let db = Firestore.firestore()
        func clean(_ value: String?) -> String? {
            guard let value else { return nil }
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        let profile = try await db.collection("industryPartnerProfiles")
            .document(uid).getDocument(source: .server)
        if let name = clean(profile.get("organizationName") as? String) { return name }

        // Older approved accounts can have registration data without a profile projection.
        let registration = try await db.collection("industryPartnerRegistrations")
            .document(uid).getDocument(source: .server)
        if registration.get("status") as? String == "approved",
           let name = clean(registration.get("organizationName") as? String) { return name }

        // Legacy provisioned partners may predate registration. Reuse their own
        // posting data only when it identifies one unambiguous organization.
        let names = try await listings(uid: uid).compactMap { clean($0.organizationName) }
        guard let first = names.first,
              names.allSatisfy({ $0.localizedCaseInsensitiveCompare(first) == .orderedSame }) else { return nil }
        return first
    }

    func listings(uid: String) async throws -> [Opportunity] {
        try authorize(uid)
        let result = try await Firestore.firestore().collection("opportunities")
            .whereField("publisherID", isEqualTo: uid).getDocuments(source: .server)
        return try result.documents.map { document in
            let listing = try document.data(as: Opportunity.self)
            guard listing.id == document.documentID, listing.publisherID == uid else {
                throw failure("An opportunity record is invalid. Contact your coordinator.")
            }
            return listing
        }.sorted { $0.updatedAt > $1.updatedAt }
    }

    nonisolated func save(_ draft: OpportunityDraft, original: Opportunity?, uid: String, newID: String) async throws -> Opportunity {
        try await authorize(uid)
        if let message = draft.validationMessage { throw failure(message) }
        let ref = Firestore.firestore().collection("opportunities").document(original?.id ?? newID)
        func dateValue(_ date: Date?) -> Any { date.map { Timestamp(date: $0) } as Any? ?? NSNull() }
        let capacity = Int(draft.capacityText.trimmingCharacters(in: .whitespacesAndNewlines))
        var fields: [String: Any] = [
            "title": draft.title,
            "organizationName": draft.organizationName,
            "description": draft.description,
            "objectives": draft.objectives,
            "deliverables": draft.deliverables,
            "location": draft.location,
            "arrangement": draft.arrangement.rawValue,
            "startDate": dateValue(draft.startDate), "endDate": dateValue(draft.endDate),
            "applicationDeadline": dateValue(draft.applicationDeadline),
            "capacity": capacity as Any? ?? NSNull(),
            "eligibility": draft.eligibility,
            "cvRequired": draft.cvRequired, "skillClusters": draft.skillClusters.map(\.rawValue),
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if let image = draft.coverImage {
            fields["coverImage"] = ["publicID": image.publicID, "secureURL": image.secureURL.absoluteString,
                                    "version": image.version, "width": image.width, "height": image.height]
        } else { fields["coverImage"] = NSNull() }
        if let original {
            // Rules reject writes after publication, even if this editor is still open.
            _ = try await Firestore.firestore().runTransaction { transaction, errorPointer in
                do {
                    let snapshot = try transaction.getDocument(ref)
                    let current = try snapshot.data(as: Opportunity.self)
                    guard current.publisherID == uid, current.status == .draft,
                          abs(current.updatedAt.timeIntervalSince(original.updatedAt)) < 0.001 else {
                        throw NSError(domain: "OpportunityPosting", code: 409,
                            userInfo: [NSLocalizedDescriptionKey: "This draft changed. Return to the list and refresh before editing."])
                    }
                    transaction.updateData(fields, forDocument: ref)
                    return nil
                } catch { errorPointer?.pointee = error as NSError; return nil }
            }
        } else {
            // A stable editor ID prevents duplicate drafts after an uncertain network response.
            var created = fields
            created["id"] = newID
            created["publisherID"] = uid
            created["status"] = OpportunityStatus.draft.rawValue
            created["createdAt"] = FieldValue.serverTimestamp()
            try await ref.setData(created)
        }
        let confirmed = try await ref.getDocument(source: .server).data(as: Opportunity.self)
        guard OpportunityDraft(opportunity: confirmed) == draft else {
            throw failure("This draft changed while saving. Return to the list and refresh before editing.")
        }
        return confirmed
    }

    func listing(id: String, uid: String) async throws -> Opportunity {
        try authorize(uid)
        return try await Firestore.firestore().collection("opportunities").document(id)
            .getDocument(source: .server).data(as: Opportunity.self)
    }

    func applicants(opportunityID: String, uid: String) async throws -> [Application] {
        try authorize(uid)
        let snapshot = try await Firestore.firestore().collection("applications")
            .whereField("opportunityID", isEqualTo: opportunityID)
            .whereField("status", isNotEqualTo: "draft").getDocuments(source: .server)
        return try snapshot.documents.map { try $0.data(as: Application.self) }
            .sorted { ($0.submittedAt ?? $0.createdAt) > ($1.submittedAt ?? $1.createdAt) }
    }

    func delete(_ listing: Opportunity, uid: String) async throws {
        try authorize(uid)
        guard listing.publisherID == uid, listing.status == .draft else { throw failure("Only your own drafts can be deleted.") }
        try await Firestore.firestore().collection("opportunities").document(listing.id).delete()
    }

    nonisolated func transition(_ listing: Opportunity, action: String, uid: String) async throws {
        try await authorize(uid)
        guard action == "publish" || action == "close" else {
            throw failure("Reopening is not available. Duplicate this listing to create a new draft.")
        }
        let target: OpportunityStatus = action == "publish" ? .published : .closed
        let source: OpportunityStatus = action == "publish" ? .draft : .published
        let ref = Firestore.firestore().collection("opportunities").document(listing.id)
        // The transaction prevents a stale screen from changing a newer listing.
        // Firestore rules independently enforce ownership, role and publication validity.
        _ = try await Firestore.firestore().runTransaction { transaction, errorPointer in
            do {
                let current = try transaction.getDocument(ref).data(as: Opportunity.self)
                guard current.id == listing.id, current.publisherID == uid else {
                    throw NSError(domain: "OpportunityPosting", code: 403,
                                  userInfo: [NSLocalizedDescriptionKey: "You can manage only your own listings."])
                }
                if current.status == target { return nil }
                guard current.status == source, current.updatedAt == listing.updatedAt else {
                    throw NSError(domain: "OpportunityPosting", code: 409,
                                  userInfo: [NSLocalizedDescriptionKey: "This listing changed. Refresh before trying again."])
                }
                if action == "publish", !OpportunityDraft(opportunity: current).sectionCompletion().allSatisfy({ $0 }) {
                    throw NSError(domain: "OpportunityPosting", code: 400,
                                  userInfo: [NSLocalizedDescriptionKey: "Complete the required fields and use a future deadline before the start date."])
                }
                transaction.updateData(["status": target.rawValue, "updatedAt": FieldValue.serverTimestamp()], forDocument: ref)
                return nil
            } catch { errorPointer?.pointee = error as NSError; return nil }
        }
    }
}
