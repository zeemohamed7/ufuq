import FirebaseAuth
import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class PrivateApplicationNoteViewModel {
    let applicationID: String
    let reviewerID: String
    var text = ""
    private(set) var record: ApplicationReview?
    private(set) var loaded = false
    private(set) var loading = false
    private(set) var saving = false
    private(set) var errorMessage: String?

    init(applicationID: String, reviewerID: String) {
        self.applicationID = applicationID
        self.reviewerID = reviewerID
    }

    var hasChanges: Bool { text != (record?.internalNote ?? "") }
    var canSave: Bool { loaded && !loading && !saving && hasChanges && text.count <= ApplicationReview.maximumNoteLength }

    func load() async {
        guard !loading, !saving else { return }
        loading = true; loaded = false; errorMessage = nil
        defer { loading = false }
        do {
            guard Auth.auth().currentUser?.uid == reviewerID else { throw Self.failure("Sign in again to view your note.") }
            // Querying the scoped pair handles an absent note without permitting reads
            // of other reviewers' documents. It also supports a single legacy note ID.
            let result = try await Firestore.firestore().collection("applicationReviews")
                .whereField("applicationID", isEqualTo: applicationID)
                .whereField("reviewerID", isEqualTo: reviewerID).limit(to: 2).getDocuments(source: .server)
            guard result.documents.count <= 1 else { throw Self.failure("Your saved note needs support before it can be edited.") }
            let saved = try result.documents.first.map { document in
                let value = try document.data(as: ApplicationReview.self)
                guard value.id == document.documentID, value.applicationID == applicationID, value.reviewerID == reviewerID else {
                    throw Self.failure("Your saved note has invalid metadata.")
                }
                return value
            }
            guard Auth.auth().currentUser?.uid == reviewerID else { throw Self.failure("Sign in again to view your note.") }
            record = saved; text = saved?.internalNote ?? ""; loaded = true
        } catch { errorMessage = error.localizedDescription }
    }

    func save() async {
        guard canSave else { return }
        saving = true; errorMessage = nil
        defer { saving = false }
        do {
            guard Auth.auth().currentUser?.uid == reviewerID else { throw Self.failure("Sign in again before saving your note.") }
            let noteText = text
            let id = record?.id ?? applicationID + "_" + reviewerID
            let reference = Firestore.firestore().collection("applicationReviews").document(id)
            if let original = record {
                _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
                    do {
                        let current = try transaction.getDocument(reference).data(as: ApplicationReview.self)
                        guard current.id == original.id, current.applicationID == original.applicationID,
                              current.reviewerID == original.reviewerID, current.updatedAt == original.updatedAt,
                              current.createdAt == original.createdAt, current.internalNote == original.internalNote else {
                            throw Self.failure("The note changed elsewhere. Copy your edits, then reload before saving.")
                        }
                        transaction.updateData(["internalNote": noteText, "updatedAt": FieldValue.serverTimestamp()], forDocument: reference)
                        return nil
                    } catch { errorPointer?.pointee = error as NSError; return nil }
                }
            } else {
                // A competing first save cannot overwrite this note: update rules
                // reject replacement of its server-assigned createdAt timestamp.
                try await reference.setData([
                    "id": id, "applicationID": applicationID, "reviewerID": reviewerID,
                    "internalNote": noteText, "createdAt": FieldValue.serverTimestamp(), "updatedAt": FieldValue.serverTimestamp()
                ])
            }
            do {
                let saved = try await reference.getDocument(source: .server).data(as: ApplicationReview.self)
                guard saved.id == id, saved.applicationID == applicationID, saved.reviewerID == reviewerID,
                      Auth.auth().currentUser?.uid == reviewerID else { throw Self.failure("Your saved note could not be verified.") }
                record = saved; text = saved.internalNote
            } catch {
                loaded = false
                throw Self.failure("Your note was saved, but could not be refreshed. Reload before editing again.")
            }
        } catch { errorMessage = error.localizedDescription }
    }

    nonisolated private static func failure(_ message: String) -> NSError {
        NSError(domain: "PrivateApplicationNote", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
