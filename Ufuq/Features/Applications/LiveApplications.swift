import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class LiveApplications {
    private(set) var opportunities: [Opportunity] = []
    private(set) var applications: [Application] = []
    private(set) var profile: StudentProfile?
    private(set) var pendingCV: UfuqModels.DocumentReference?
    var busy = false
    var error: String?
    let account: UserAccount

    init(account: UserAccount) { self.account = account }

    func load() async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let db = Firestore.firestore()
            let listings = try await db.collection("opportunities")
                .whereField("status", isEqualTo: "published").getDocuments(source: .server)
            opportunities = try listings.documents.map {
                let value = try $0.data(as: Opportunity.self)
                guard value.id == $0.documentID else { throw failure("An opportunity has an invalid ID.") }
                return value
            }
            let records = try await db.collection("applications")
                .whereField("studentID", isEqualTo: account.id).getDocuments(source: .server)
            applications = try records.documents.map {
                let value = try $0.data(as: Application.self)
                guard value.id == $0.documentID, value.studentID == account.id else {
                    throw failure("An application has an invalid ID.")
                }
                return value
            }.sorted { $0.updatedAt > $1.updatedAt }
            for id in Set(applications.map(\.opportunityID)).subtracting(opportunities.map(\.id)) {
                do {
                    let document = try await db.collection("opportunities").document(id).getDocument(source: .server)
                    if document.exists {
                        let value = try document.data(as: Opportunity.self)
                        guard value.id == id else { throw failure("An opportunity has an invalid ID.") }
                        opportunities.append(value)
                    }
                } catch let error as NSError where error.domain == FirestoreErrorDomain &&
                    error.code == FirestoreErrorCode.permissionDenied.rawValue {
                    // Closed or removed listings may no longer be student-readable.
                    // Keep the application visible as an unavailable opportunity.
                    continue
                }
            }
            let document = try await db.collection("studentProfiles").document(account.id).getDocument(source: .server)
            profile = document.exists ? try document.data(as: StudentProfile.self) : nil
            if let profile, profile.id != account.id { throw failure("Your profile has an invalid ID.") }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func uploadCV(_ file: CVFile) async throws {
        guard profile != nil else { throw failure("Complete your student profile before uploading a CV.") }
        pendingCV = try await FirebaseCVService().upload(file, uid: account.id)
        try await savePendingCV()
    }

    func savePendingCV() async throws {
        guard let uploaded = pendingCV else { return }
        let metadata = try Firestore.Encoder().encode(uploaded)
        // Retain pending metadata on failure so Retry saves the same immutable upload.
        // Updating only these fields preserves unrelated profile edits.
        try await Firestore.firestore().collection("studentProfiles").document(account.id)
            .updateData(["cv": metadata, "updatedAt": FieldValue.serverTimestamp()])
        profile?.cv = uploaded
        pendingCV = nil
    }

    func application(for id: String) -> Application? {
        applications.first { $0.opportunityID == id }
    }

    func saveDraft(opportunity: Opportunity, original: Application?, motivation: String,
                   experience: String) async throws -> Application {
        guard profile != nil else { throw failure("Your student profile needs to be provisioned before applying.") }
        let id = original?.id ?? "\(account.id)_\(opportunity.id)"
        let reference = Firestore.firestore().collection("applications").document(id)
        let now = Date()
        // Drafts store editable text only. Profile/CV snapshots and consent belong to trusted submission.
        let value = Application(id: id, opportunityID: opportunity.id, studentID: account.id,
            snapshot: nil, motivation: motivation.trimmingCharacters(in: .whitespacesAndNewlines),
            relevantExperience: experience, consentedAt: nil,
            status: .draft, submittedAt: nil,
            createdAt: original?.createdAt ?? now, updatedAt: now)
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let document = try transaction.getDocument(reference)
                if document.exists {
                    let current = try document.data(as: Application.self)
                    guard let original, current.status == .draft,
                          current.updatedAt == original.updatedAt else {
                        throw NSError(domain: "Applications", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "This application changed. Reopen it before saving again."])
                    }
                } else if original != nil {
                    throw NSError(domain: "Applications", code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "This draft is no longer available."])
                }
                var fields = try Firestore.Encoder().encode(value)
                fields["updatedAt"] = FieldValue.serverTimestamp()
                if original == nil { fields["createdAt"] = FieldValue.serverTimestamp() }
                transaction.setData(fields, forDocument: reference)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        let document = try await reference.getDocument(source: .server)
        let saved = try document.data(as: Application.self)
        applications.removeAll { $0.id == saved.id }
        applications.insert(saved, at: 0)
        return saved
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "Applications", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
