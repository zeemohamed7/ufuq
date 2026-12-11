import FirebaseAuth
import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class PublisherApplicantProfileViewModel {
    private(set) var profile: StudentProfile?
    private(set) var student: UserAccount?
    private(set) var loading = false
    private(set) var errorMessage: String?

    func load(applicationID: String, partnerID: String) async {
        guard !loading else { return }
        loading = true
        profile = nil
        student = nil
        errorMessage = nil
        defer { loading = false }
        do {
            guard Auth.auth().currentUser?.uid == partnerID else {
                throw failure("Sign in again to view this profile.")
            }
            let db = Firestore.firestore()
            let application = try await db.collection("applications").document(applicationID)
                .getDocument(source: .server).data(as: Application.self)
            guard application.id == applicationID, application.studentID != partnerID else {
                throw failure("This applicant profile is unavailable.")
            }
            // This is an application reference, not a client-granted permission.
            // Rules validate the relationship on this write and on every profile read.
            try await db.collection("publisherApplicantAccess").document(partnerID)
                .collection("students").document(application.studentID).setData([
                    "publisherID": partnerID, "studentID": application.studentID,
                    "applicationID": applicationID, "updatedAt": FieldValue.serverTimestamp()
                ])
            let profileDocument = try await db.collection("studentProfiles").document(application.studentID)
                .getDocument(source: .server)
            let accountDocument = try await db.collection("users").document(application.studentID)
                .getDocument(source: .server)
            let currentProfile = try profileDocument.data(as: StudentProfile.self)
            let currentStudent = try accountDocument.data(as: UserAccount.self)
            guard currentProfile.id == application.studentID, currentStudent.id == application.studentID,
                  Auth.auth().currentUser?.uid == partnerID else {
                throw failure("This applicant profile is unavailable.")
            }
            profile = currentProfile
            student = currentStudent
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "ApplicantProfile", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
