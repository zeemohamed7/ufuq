import FirebaseAuth
import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class PublisherApplicationsViewModel {
    let account: UserAccount
    private(set) var applications: [Application] = []
    private(set) var listings: [Opportunity] = []
    private(set) var loading = false
    private(set) var decidingIDs: Set<String> = []
    private(set) var errorMessage: String?

    init(account: UserAccount) { self.account = account }

    func load() async {
        guard !loading, decidingIDs.isEmpty else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let db = Firestore.firestore()
            let documents = try await db.collection("opportunities")
                .whereField("publisherID", isEqualTo: account.id).getDocuments(source: .server)
            let owned = try documents.documents.map { document in
                let listing = try document.data(as: Opportunity.self)
                guard listing.id == document.documentID, listing.publisherID == account.id else {
                    throw Self.failure("An opportunity has invalid ownership metadata.")
                }
                return listing
            }
            var received: [Application] = []
            for listing in owned {
                let records = try await db.collection("applications")
                    .whereField("opportunityID", isEqualTo: listing.id)
                    .whereField("status", in: ["submitted", "reviewing", "shortlisted", "offered", "accepted", "rejected", "declined", "withdrawn"])
                    .getDocuments(source: .server)
                for document in records.documents {
                    let application = try document.data(as: Application.self)
                    guard application.id == document.documentID,
                          application.opportunityID == listing.id, application.status != .draft else {
                        throw Self.failure("An application has invalid listing metadata.")
                    }
                    received.append(application)
                }
            }
            listings = owned
            applications = received.sorted { ($0.submittedAt ?? $0.createdAt) > ($1.submittedAt ?? $1.createdAt) }
        } catch {
            // Retain previously loaded records and visibly report failed refreshes.
            errorMessage = error.localizedDescription
        }
    }

    func update(_ original: Application, action: PublisherApplicationAction, offer: PlacementOffer? = nil) async throws {
        guard Auth.auth().currentUser?.uid == account.id else {
            throw Self.failure("Sign in again to review applications.")
        }
        guard !loading, !decidingIDs.contains(original.id) else {
            throw Self.failure("Wait for the current application update to finish.")
        }
        guard original.studentID != account.id else {
            throw Self.failure("You cannot review your own application.")
        }
        guard action.canApply(to: original.status) else {
            throw Self.failure("This action is no longer available. Refresh the application.")
        }
        if action == .offer, offer?.isValid(at: Date()) != true {
            throw Self.failure("Enter offer terms and a future response deadline.")
        }
        decidingIDs.insert(original.id)
        defer { decidingIDs.remove(original.id) }
        let uid = account.id
        let db = Firestore.firestore()
        let reference = db.collection("applications").document(original.id)
        let listingReference = db.collection("opportunities").document(original.opportunityID)
        let eventID = original.id + "_" + action.status.rawValue
        let event = db.collection("applicationEvents").document(eventID)
        let notification = db.collection("users").document(original.studentID)
            .collection("notifications").document(eventID)
        // Application, audit event and student notification are one atomic decision.
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let current = try transaction.getDocument(reference).data(as: Application.self)
                let listing = try transaction.getDocument(listingReference)
                    .data(as: Opportunity.self)
                guard current.id == reference.documentID,
                      current.opportunityID == original.opportunityID, current.studentID == original.studentID,
                      current.studentID != uid, listing.id == current.opportunityID,
                      listing.publisherID == uid, listing.status != .draft else {
                    throw Self.failure("You no longer have permission to review this application.")
                }
                if current.status == action.status {
                    // A retry after an interrupted acknowledgement must not send another notification.
                    let savedEvent = try transaction.getDocument(event).data(as: ApplicationEvent.self)
                    guard savedEvent.id == eventID, savedEvent.actorID == uid,
                          savedEvent.applicationID == current.id, savedEvent.status == action.status else {
                        throw Self.failure("This application's status has changed. Refresh before trying again.")
                    }
                    return nil
                }
                guard action.canApply(to: current.status), current.updatedAt == original.updatedAt else {
                    throw Self.failure("This application changed on another device. Refresh before making a decision.")
                }
                if action == .offer {
                    guard current.snapshot?.cv != nil else {
                        throw Self.failure("An offer requires a submitted applicant snapshot and CV.")
                    }
                    guard let capacity = listing.capacity, capacity > 0 else {
                        throw Self.failure("Set the placement capacity before sending an offer.")
                    }
                }
                var changes: [String: Any] = ["status": action.status.rawValue, "updatedAt": FieldValue.serverTimestamp()]
                if action == .offer, let offer { changes["offer"] = try Firestore.Encoder().encode(offer) }
                transaction.updateData(changes, forDocument: reference)
                transaction.setData([
                    "id": eventID, "applicationID": current.id, "actorID": uid,
                    "status": action.status.rawValue, "studentVisibleMessage": action.eventMessage,
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: event)
                transaction.setData([
                    "id": eventID, "recipientID": current.studentID,
                    "title": action.notificationTitle,
                    "message": action.notificationMessage(opportunityTitle: listing.title),
                    "destination": NotificationDestination.application.rawValue, "recordID": current.id,
                    "createdAt": FieldValue.serverTimestamp(), "readAt": NSNull()
                ], forDocument: notification)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        do {
            let saved = try await reference.getDocument(source: .server).data(as: Application.self)
            applications.removeAll { $0.id == saved.id }
            applications.append(saved)
            applications.sort { $0.updatedAt > $1.updatedAt }
        } catch {
            throw Self.failure("Your update was saved, but its status could not be refreshed. Refresh before retrying.")
        }
    }

    nonisolated private static func failure(_ message: String) -> NSError {
        NSError(domain: "PublisherApplications", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
