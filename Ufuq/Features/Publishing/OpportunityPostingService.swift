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
        let collection = Firestore.firestore().collection("opportunities")
        let owned = try await collection.whereField("publisherID", isEqualTo: uid).getDocuments(source: .server)
        let shared = try await collection.whereField("contactIDs", arrayContains: uid).getDocuments(source: .server)
        let documents = Dictionary((owned.documents + shared.documents).map { ($0.documentID, $0) },
                                   uniquingKeysWith: { _, newest in newest })
        return try documents.values.map { document in
            let listing = try document.data(as: Opportunity.self)
            guard listing.id == document.documentID, listing.canManagePosting(uid) else {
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
                    guard current.canManagePosting(uid), current.status == .draft,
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
            let membership = try await Firestore.firestore().collection("partnerMemberships")
                .document(uid).getDocument(source: .server)
            if membership.exists {
                guard let owner = membership.get("ownerID") as? String,
                      let contacts = membership.get("contactIDs") as? [String],
                      owner == uid || contacts.contains(uid) else {
                    throw failure("Organisation access changed. Refresh and try again.")
                }
                created["publisherID"] = owner
                created["contactIDs"] = contacts
            } else {
                created["publisherID"] = uid
            }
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
        guard listing.canManagePosting(uid), listing.status == .draft else { throw failure("You can only delete drafts you manage.") }
        try await Firestore.firestore().collection("opportunities").document(listing.id).delete()
    }

    private struct CloseNotificationTarget: Sendable {
        let applicationID: String
        let studentID: String
        let notificationID: String
        let applicationRef: FirebaseFirestore.DocumentReference
        let notificationRef: FirebaseFirestore.DocumentReference
    }

    private nonisolated static let notifiableCloseStatuses: Set<ApplicationStatus> = [
        .submitted, .reviewing, .shortlisted, .offered
    ]
    // Keep atomic notification lookups within Firestore Security Rules' 20-lookup transaction cap.
    private nonisolated static let maximumClosedNotifications = 16

    private nonisolated static func closePriority(for status: ApplicationStatus) -> Int {
        switch status {
        case .offered: 0
        case .shortlisted: 1
        case .reviewing: 2
        case .submitted: 3
        default: 4
        }
    }

    private nonisolated static func closeNotificationTargets(
        for opportunityID: String,
        in db: Firestore
    ) async throws -> [CloseNotificationTarget] {
        let snapshot = try await db.collection("applications")
            .whereField("opportunityID", isEqualTo: opportunityID)
            .whereField("status", isNotEqualTo: "draft")
            .getDocuments(source: .server)
        let activeApplications = try snapshot.documents.map { try $0.data(as: Application.self) }
            .filter { notifiableCloseStatuses.contains($0.status) }
            .sorted { lhs, rhs in
                let leftPriority = closePriority(for: lhs.status)
                let rightPriority = closePriority(for: rhs.status)
                if leftPriority != rightPriority { return leftPriority < rightPriority }
                return (lhs.submittedAt ?? lhs.createdAt) > (rhs.submittedAt ?? rhs.createdAt)
            }
            .prefix(maximumClosedNotifications)
        return activeApplications.map { application in
            let notificationID = "\(application.id)_closed"
            return CloseNotificationTarget(
                applicationID: application.id,
                studentID: application.studentID,
                notificationID: notificationID,
                applicationRef: db.collection("applications").document(application.id),
                notificationRef: db.collection("users").document(application.studentID)
                    .collection("notifications").document(notificationID)
            )
        }
    }

    nonisolated func transition(_ listing: Opportunity, action: String, uid: String) async throws {
        try await authorize(uid)
        guard action == "publish" || action == "close" else {
            throw failure("Reopening is not available. Duplicate this listing to create a new draft.")
        }
        let target: OpportunityStatus = action == "publish" ? .published : .closed
        let source: OpportunityStatus = action == "publish" ? .draft : .published
        let db = Firestore.firestore()
        let ref = db.collection("opportunities").document(listing.id)
        let closeTargets = action == "close"
            ? try await Self.closeNotificationTargets(for: listing.id, in: db)
            : []
        // The transaction prevents a stale screen from changing a newer listing.
        // Firestore rules independently enforce ownership, role and publication validity.
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let current = try transaction.getDocument(ref).data(as: Opportunity.self)
                guard current.id == listing.id, current.canManagePosting(uid) else {
                    throw NSError(domain: "OpportunityPosting", code: 403,
                                  userInfo: [NSLocalizedDescriptionKey: "You no longer manage this listing."])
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
                var verifiedTargets: [CloseNotificationTarget] = []
                for candidate in closeTargets {
                    let appSnapshot = try transaction.getDocument(candidate.applicationRef)
                    guard appSnapshot.exists,
                          let liveApplication = try? appSnapshot.data(as: Application.self),
                          liveApplication.id == candidate.applicationID,
                          liveApplication.opportunityID == listing.id,
                          liveApplication.studentID == candidate.studentID,
                          Self.notifiableCloseStatuses.contains(liveApplication.status) else {
                        continue
                    }
                    verifiedTargets.append(candidate)
                }
                let timestamp = FieldValue.serverTimestamp()
                transaction.updateData(["status": target.rawValue, "updatedAt": timestamp], forDocument: ref)
                let oppTitle = current.title.isEmpty ? "this opportunity" : current.title
                let message = "Applications for \(oppTitle) have closed. Your existing application remains under consideration."
                for candidate in verifiedTargets {
                    transaction.setData([
                        "id": candidate.notificationID,
                        "recipientID": candidate.studentID,
                        "title": "Opportunity closed",
                        "message": message,
                        "destination": NotificationDestination.application.rawValue,
                        "recordID": candidate.applicationID,
                        "createdAt": timestamp,
                        "readAt": NSNull()
                    ], forDocument: candidate.notificationRef)
                }
                return nil
            } catch { errorPointer?.pointee = error as NSError; return nil }
        }
    }
}
