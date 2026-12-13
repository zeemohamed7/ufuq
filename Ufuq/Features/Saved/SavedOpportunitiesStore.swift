import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

/// Loads, saves and removes a student's saved opportunities in
/// users/{uid}/savedOpportunities/{opportunityID} (see docs/DATA_MODEL.md).
/// The Firestore rules only allow: read and delete by the owner, and create with
/// exactly id, studentID, opportunityID and a server-timestamp createdAt.
@MainActor
@Observable
final class SavedOpportunitiesStore {
    private(set) var saved: [SavedOpportunity] = []
    private(set) var busyIDs: Set<String> = []
    private(set) var loading = false
    var errorMessage: String?

    private let userID: String

    init(userID: String) { self.userID = userID }

    enum StoreError: LocalizedError {
        case invalidRecord
        var errorDescription: String? { "A saved opportunity record is invalid." }
    }

    var savedIDs: Set<String> { Set(saved.map(\.opportunityID)) }

    func isSaved(_ opportunityID: String) -> Bool { savedIDs.contains(opportunityID) }

    func savedDate(for opportunityID: String) -> Date? {
        saved.first { $0.opportunityID == opportunityID }?.createdAt
    }

    private var collection: CollectionReference {
        Firestore.firestore().collection("users").document(userID).collection("savedOpportunities")
    }

    /// Reads the student's saved documents, newest first.
    func load() async {
        guard !loading else { return }
        guard FirebaseBootstrap.status == .ready else {
            errorMessage = "Saved opportunities are unavailable right now."
            return
        }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let result = try await collection.getDocuments(source: .server)
            saved = try result.documents.map { document in
                let item = try document.data(as: SavedOpportunity.self)
                guard item.id == document.documentID, item.studentID == userID else {
                    throw StoreError.invalidRecord
                }
                return item
            }.sorted { $0.createdAt > $1.createdAt }
        } catch {
            errorMessage = message(for: error)
        }
    }

    /// Saves the opportunity if it is not saved, or removes it if it is.
    func toggle(_ opportunityID: String) async {
        guard !busyIDs.contains(opportunityID) else { return }
        busyIDs.insert(opportunityID)
        errorMessage = nil
        defer { busyIDs.remove(opportunityID) }
        do {
            if isSaved(opportunityID) {
                try await collection.document(opportunityID).delete()
                saved.removeAll { $0.opportunityID == opportunityID }
            } else {
                // The rules require createdAt to equal the server time, so use a server timestamp.
                try await collection.document(opportunityID).setData([
                    "id": opportunityID,
                    "studentID": userID,
                    "opportunityID": opportunityID,
                    "createdAt": FieldValue.serverTimestamp()
                ])
                await load() // read back so the saved date comes from the server
            }
        } catch {
            errorMessage = message(for: error)
        }
    }

    private func message(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == FirestoreErrorDomain,
           nsError.code == FirestoreErrorCode.permissionDenied.rawValue {
            return "You don't have permission to save this opportunity."
        }
        return error.localizedDescription
    }
}
