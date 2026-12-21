import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
enum LaunchProposalService {
    static let maximumSize = EncryptedPDFStore.maximumSize

    struct Reflection: Sendable {
        let launchID: String
        let completedWork: String
        let nextAction: String
        let individualContribution: String
    }

    static func submit(file: CVFile?, milestone: Milestone, reflection: Reflection? = nil) async throws {
        guard (file?.data.count ?? 0) <= maximumSize else { throw Failure("Choose a PDF of 7 MiB or smaller.") }
        let db = Firestore.firestore()
        let milestoneRef = db.collection("milestones").document(milestone.id)
        let submission = db.collection("progressSubmissions").document()
        let pdf = db.collection("launchProposalPDFs").document(submission.documentID)
        let sid = submission.documentID
        let asset: EncryptedPDFStore.CloudinaryAsset?
        if let file { asset = try await EncryptedPDFStore.upload(file.data, id: sid, folder: .proposals) } else { asset = nil }
        let timestamp = FieldValue.serverTimestamp()
        let selectedAt = Timestamp(date: Date())
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let snapshot = try transaction.getDocument(milestoneRef)
                let state = snapshot.data() ?? [:]
                let status = state["status"] as? String
                guard status == "inProgress" || status == "changesRequested" ||
                      (reflection != nil && status == "upcoming") else {
                    throw Failure("This stage is no longer open for submission.")
                }
                let version = (state["currentVersion"] as? Int ?? 0) + 1
                var record: [String: Any] = [
                    "id": sid, "projectID": milestone.projectID, "milestoneID": milestone.id,
                    "studentID": milestone.studentID, "version": version,
                    "completedWork": reflection?.completedWork ?? "",
                    "nextAction": reflection?.nextAction ?? "",
                    "individualContribution": reflection?.individualContribution ?? "",
                    "images": [], "evidence": [], "createdAt": timestamp, "submittedAt": timestamp
                ]
                if let reflection { record["launchMilestoneID"] = reflection.launchID }
                if let previous = state["currentSubmissionID"] as? String {
                    record["previousSubmissionID"] = previous
                }
                if let file, let asset {
                    record["evidence"] = [[
                        "id": sid, "storagePath": "launchProposalPDFs/" + sid, "fileName": file.name,
                        "contentType": "application/pdf", "byteCount": file.data.count,
                        "uploadedBy": milestone.studentID, "uploadedAt": selectedAt
                    ]]
                    transaction.setData(["encryptedURL": asset.url.absoluteString, "key": asset.key], forDocument: pdf)
                }
                transaction.setData(record, forDocument: submission)
                transaction.updateData(["status": "pendingReview", "currentSubmissionID": sid, "currentVersion": version],
                                       forDocument: milestoneRef)
            } catch let failure {
                error?.pointee = failure as NSError
            }
            return nil
        }
    }

    static func current(milestoneID: String) async throws -> ProgressSubmission {
        let db = Firestore.firestore()
        let snapshot = try await db.collection("milestones").document(milestoneID).getDocument(source: .server)
        guard snapshot.data()?["status"] as? String == "pendingReview",
              let sid = snapshot.data()?["currentSubmissionID"] as? String else {
            throw Failure("There’s no current submission awaiting review.")
        }
        return try await db.collection("progressSubmissions").document(sid)
            .getDocument(source: .server).data(as: ProgressSubmission.self)
    }

    static func pdf(_ submission: ProgressSubmission) async throws -> Data {
        let snapshot = try await Firestore.firestore().collection("launchProposalPDFs")
            .document(submission.id).getDocument(source: .server)
        if let data = snapshot.data()?["data"] as? Data { return data }
        guard let values = snapshot.data(),
              let rawURL = values["encryptedURL"] as? String, let url = URL(string: rawURL),
              let key = values["key"] as? Data, key.count == 32,
              let file = submission.evidence.first, file.byteCount > 0, file.byteCount <= maximumSize else {
            throw Failure("The proposal PDF is unavailable.")
        }
        return try await EncryptedPDFStore.download(url: url, id: submission.id, folder: .proposals,
                                                    key: key, byteCount: file.byteCount)
    }

    static func review(_ submission: ProgressSubmission, decision: ReviewDecision, feedback: String) async throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw Failure("Sign in to review this proposal.") }
        let note = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard note.count <= 5000, decision == .approved || !note.isEmpty else {
            throw Failure("Provide feedback of up to 5,000 characters when requesting a revision.")
        }
        let db = Firestore.firestore()
        let milestone = db.collection("milestones").document(submission.milestoneID)
        let review = db.collection("submissionReviews").document(submission.id)
        let timestamp = FieldValue.serverTimestamp()
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let snapshot = try transaction.getDocument(milestone)
                guard snapshot.data()?["status"] as? String == "pendingReview",
                      snapshot.data()?["currentSubmissionID"] as? String == submission.id else {
                    throw Failure("This revision has already been reviewed or replaced.")
                }
                var update: [String: Any] = ["status": decision.rawValue]
                if decision == .approved { update["approvedAt"] = timestamp }
                transaction.updateData(update, forDocument: milestone)
                transaction.setData([
                    "id": submission.id, "submissionID": submission.id, "reviewerID": uid,
                    "decision": decision.rawValue, "feedback": note, "requestedChanges": [],
                    "verifiedSkills": [], "createdAt": timestamp
                ], forDocument: review)
            } catch let failure {
                error?.pointee = failure as NSError
            }
            return nil
        }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
