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
                let document = try await db.collection("opportunities").document(id).getDocument(source: .server)
                if document.exists {
                    let value = try document.data(as: Opportunity.self)
                    guard value.id == id else { throw failure("An opportunity has an invalid ID.") }
                    opportunities.append(value)
                }
            }
            let document = try await db.collection("studentProfiles").document(account.id).getDocument(source: .server)
            profile = document.exists ? try document.data(as: StudentProfile.self) : nil
            if let profile, profile.id != account.id { throw failure("Your profile has an invalid ID.") }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func application(for id: String) -> Application? {
        applications.first { $0.opportunityID == id }
    }

    func save(opportunity: Opportunity, original: Application?, motivation: String,
              experience: String, includeCV: Bool, submit: Bool) async throws -> Application {
        guard let profile else { throw failure("Your student profile needs to be provisioned before applying.") }
        let id = original?.id ?? "\(account.id)__\(opportunity.id)"
        let reference = Firestore.firestore().collection("applications").document(id)
        let now = Date()
        let snapshot = ApplicantSnapshot(displayName: account.displayName, programme: profile.programme,
                                        skills: profile.skills, cv: includeCV ? profile.cv : nil)
        let value = Application(id: id, opportunityID: opportunity.id, studentID: account.id,
            snapshot: snapshot, motivation: motivation.trimmingCharacters(in: .whitespacesAndNewlines),
            relevantExperience: experience, consentedAt: submit ? now : nil,
            status: submit ? .submitted : .draft, submittedAt: submit ? now : nil,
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
                if submit {
                    fields["submittedAt"] = FieldValue.serverTimestamp()
                    fields["consentedAt"] = FieldValue.serverTimestamp()
                }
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
