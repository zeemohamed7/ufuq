import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
enum PartnerProjectApprovalService {
    struct Item: Identifiable, Sendable {
        let milestone: Milestone
        let submission: ProgressSubmission?
        let decision: PartnerProjectDecision?
        let proposalMilestoneID: String
        let proposalApproved: Bool
        var id: String { milestone.id }
        var kind: PartnerDecisionKind { milestone.stage == .launch ? .proposalApproval : .finalSignOff }
        var title: String { kind == .proposalApproval ? "Proposal approval" : "Final sign-off" }
        var ready: Bool {
            submission != nil && decision == nil &&
            (kind == .proposalApproval || (milestone.status == .approved && proposalApproved))
        }
    }

    static func decision(submissionID: String) async throws -> PartnerProjectDecision? {
        let snapshot = try await Firestore.firestore().collection("partnerProjectDecisions")
            .document(submissionID).getDocument(source: .server)
        guard snapshot.exists else { return nil }
        let record = try snapshot.data(as: PartnerProjectDecision.self)
        guard record.id == submissionID, record.submissionID == submissionID else {
            throw LaunchProposalService.Failure("The partner decision is invalid. Refresh and try again.")
        }
        return record
    }

    static func items(projectID: String) async throws -> [Item] {
        let db = Firestore.firestore()
        let documents = try await db.collection("milestones").whereField("projectID", isEqualTo: projectID)
            .getDocuments(source: .server).documents
        var output: [Item] = []
        for document in documents {
            let milestone = try document.data(as: Milestone.self)
            guard milestone.id == document.documentID, milestone.projectID == projectID else {
                throw LaunchProposalService.Failure("The project stages changed. Refresh and try again.")
            }
            guard milestone.stage == .launch || milestone.stage == .landing else { continue }
            var submission: ProgressSubmission?
            var receipt: PartnerProjectDecision?
            if let sid = document.get("currentSubmissionID") as? String {
                submission = try await db.collection("progressSubmissions").document(sid)
                    .getDocument(source: .server).data(as: ProgressSubmission.self)
                guard submission?.id == sid, submission?.milestoneID == milestone.id,
                      submission?.studentID == milestone.studentID, submission?.projectID == projectID else {
                    throw LaunchProposalService.Failure("The submitted revision changed. Refresh and try again.")
                }
                receipt = try await decision(submissionID: sid)
            }
            let proposal = documents.first { $0.get("studentID") as? String == milestone.studentID && $0.get("stage") as? String == "launch" }
            var proposalApproved = false
            if let sid = proposal?.get("currentSubmissionID") as? String {
                proposalApproved = try await decision(submissionID: sid)?.kind == .proposalApproval
            }
            output.append(Item(milestone: milestone, submission: submission, decision: receipt,
                               proposalMilestoneID: proposal?.documentID ?? "", proposalApproved: proposalApproved))
        }
        return output.sorted {
            if $0.milestone.studentID != $1.milestone.studentID { return $0.milestone.studentID < $1.milestone.studentID }
            return $0.kind == .proposalApproval && $1.kind != .proposalApproval
        }
    }

    static func approve(_ item: Item, feedback: String) async throws {
        guard let uid = Auth.auth().currentUser?.uid, let submission = item.submission, item.ready else {
            throw LaunchProposalService.Failure("This revision is not ready for a partner decision.")
        }
        let db = Firestore.firestore()
        let receipt = db.collection("partnerProjectDecisions").document(submission.id)
        let stage = db.collection("milestones").document(item.id)
        let project = db.collection("projects").document(item.milestone.projectID)
        let account = db.collection("users").document(uid)
        let note = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard note.count <= 2000 else { throw LaunchProposalService.Failure("Use at most 2,000 characters.") }
        _ = try await db.runTransaction { @Sendable transaction, error in
            let db = Firestore.firestore()
            do {
                let current = try transaction.getDocument(stage)
                let team = try transaction.getDocument(project)
                let signer = try transaction.getDocument(account)
                let existing = try transaction.getDocument(receipt)
                guard current.get("currentSubmissionID") as? String == submission.id,
                      (team.get("industryPartnerIDs") as? [String] ?? []).contains(uid),
                      signer.get("status") as? String == "active" else {
                    throw LaunchProposalService.Failure("The submission or your project access changed. Refresh and try again.")
                }
                if existing.exists {
                    guard existing.get("kind") as? String == item.kind.rawValue else {
                        throw LaunchProposalService.Failure("A different decision is already recorded.")
                    }
                    return nil
                }
                if item.kind == .finalSignOff {
                    let proposal = try transaction.getDocument(db.collection("milestones").document(item.proposalMilestoneID))
                    guard let sid = proposal.get("currentSubmissionID") as? String else {
                        throw LaunchProposalService.Failure("The current proposal needs partner approval first.")
                    }
                    let approval = try transaction.getDocument(db.collection("partnerProjectDecisions").document(sid))
                    guard current.get("status") as? String == "approved",
                          approval.get("kind") as? String == "proposalApproval" else {
                        throw LaunchProposalService.Failure("Final sign-off needs proposal approval and academic approval of Demo & viva voce.")
                    }
                }
                transaction.setData([
                    "id": submission.id, "submissionID": submission.id, "milestoneID": item.id,
                    "projectID": item.milestone.projectID, "studentID": item.milestone.studentID,
                    "partnerID": uid, "partnerName": signer.get("displayName") as? String ?? "",
                    "kind": item.kind.rawValue, "feedback": note,
                    "proposalMilestoneID": item.proposalMilestoneID, "createdAt": FieldValue.serverTimestamp()
                ], forDocument: receipt)
            } catch let failure { error?.pointee = failure as NSError }
            return nil
        }
    }
}
