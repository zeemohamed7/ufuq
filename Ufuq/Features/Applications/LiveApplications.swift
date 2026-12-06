import FirebaseAuth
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
    private(set) var withdrawingIDs: Set<String> = []
    private(set) var pendingCV: UfuqModels.DocumentReference?
    var busy = false
    var error: String?
    let account: UserAccount

    init(account: UserAccount) { self.account = account }

    func load() async {
        guard !busy, withdrawingIDs.isEmpty else { return }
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
        do {
            // Await Storage acknowledgement before retaining any reference for Firestore.
            pendingCV = try await FirebaseCVService().upload(file, uid: account.id)
        } catch {
            throw failure("CV upload failed; your profile was not changed. \(error.localizedDescription)")
        }
        try await savePendingCV()
    }

    func savePendingCV() async throws {
        guard let uploaded = pendingCV else { return }
        let metadata = try Firestore.Encoder().encode(uploaded)
        // Retain pending metadata on failure so Retry saves the same immutable upload.
        // Updating only these fields preserves unrelated profile edits.
        guard profile?.id == account.id else { throw failure("Reload your student profile before saving the CV.") }
        guard Auth.auth().currentUser?.uid == account.id else {
            throw failure("Sign in again before saving the uploaded CV to your profile.")
        }
        do {
            try await Firestore.firestore().collection("studentProfiles").document(account.id)
                .updateData(["cv": metadata, "updatedAt": FieldValue.serverTimestamp()])
        } catch {
            // Keep pendingCV for metadata-only retry; never advertise it as the saved profile CV.
            throw failure("Your PDF uploaded, but saving it to your profile failed. Retry saving the CV. \(error.localizedDescription)")
        }
        profile?.cv = uploaded
        pendingCV = nil
    }

    func application(for id: String) -> Application? {
        applications.first { $0.opportunityID == id }
    }

    func saveDraft(opportunity: Opportunity, original: Application?, motivation: String,
                   experience: String) async throws -> Application {
        let id = original?.id ?? "\(account.id)_\(opportunity.id)"
        let now = Date()
        // Drafts store editable text only. Profile/CV snapshots and consent belong to trusted submission.
        let value = Application(id: id, opportunityID: opportunity.id, studentID: account.id,
            snapshot: nil, motivation: motivation.trimmingCharacters(in: .whitespacesAndNewlines),
            relevantExperience: experience, consentedAt: nil,
            status: .draft, submittedAt: nil,
            createdAt: original?.createdAt ?? now, updatedAt: now)
        let reference = Firestore.firestore().collection("applications").document(id)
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

    func withdraw(applicationID: String) async throws {
        guard !busy else { throw failure("Wait for the application refresh to finish, then try again.") }
        guard !withdrawingIDs.contains(applicationID) else { return }
        withdrawingIDs.insert(applicationID)
        defer { withdrawingIDs.remove(applicationID) }

        let uid = account.id
        let reference = Firestore.firestore().collection("applications").document(applicationID)
        let event = Firestore.firestore().collection("applicationEvents").document(applicationID + "_withdrawn")
        // Transaction retries recheck the latest status, including concurrent offer acceptance.
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let document = try transaction.getDocument(reference)
                let current = try document.data(as: Application.self)
                guard current.id == applicationID, current.studentID == uid else {
                    throw NSError(domain: "Applications", code: 3,
                        userInfo: [NSLocalizedDescriptionKey: "This application does not belong to your account."])
                }
                // A repeated request must not create another withdrawal or history event.
                if current.status == .withdrawn { return nil }
                guard current.status.canWithdraw else {
                    throw NSError(domain: "Applications", code: 4,
                        userInfo: [NSLocalizedDescriptionKey: "This application's status changed. Refresh to see the available actions."])
                }
                transaction.updateData(["status": "withdrawn", "updatedAt": FieldValue.serverTimestamp()],
                                       forDocument: reference)
                transaction.setData([
                    "id": event.documentID, "applicationID": applicationID, "actorID": uid,
                    "status": "withdrawn", "studentVisibleMessage": "You withdrew this application.",
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: event)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        let document = try await reference.getDocument(source: .server)
        let saved = try document.data(as: Application.self)
        applications.removeAll { $0.id == saved.id }
        applications.append(saved)
        applications.sort { $0.updatedAt > $1.updatedAt }
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "Applications", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
