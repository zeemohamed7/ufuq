import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
enum PartnerProjectApprovalService {
    struct QueueItem: Identifiable, Sendable {
        let project: Project
        let review: Item
        let studentName: String
        var id: String { review.id }
    }

    static func pendingActions(uid: String) async throws -> [QueueItem] {
        let projects = try await FirebaseProjectService().projects(uid: uid, role: .industryPartner)
        var result: [QueueItem] = []
        for project in projects where project.status != .cancelled && project.industryPartnerIDs.contains(uid) {
            try Task.checkCancellation()
            let projectItems = try await items(project: project)
            try await reconcileCompletions(project: project, items: projectItems)
            let reviews = projectItems.filter {
                project.studentIDs.contains($0.milestone.studentID) && $0.ready
            }
            guard !reviews.isEmpty else { continue }
            let roster = await DiscussionMember.roster(project, ids: Array(Set(reviews.map { $0.milestone.studentID })))
            let names = Dictionary(roster.map { ($0.id, $0.name == $0.role ? "Name unavailable" : $0.name) },
                                   uniquingKeysWith: { first, _ in first })
            result += reviews.map {
                QueueItem(project: project, review: $0, studentName: names[$0.milestone.studentID] ?? "Name unavailable")
            }
        }
        return result.sorted {
            let first = $0.review.submission?.submittedAt ?? .distantFuture
            let second = $1.review.submission?.submittedAt ?? .distantFuture
            return first == second ? $0.id < $1.id : first < second
        }
    }

    static func reconcileCompletions(project: Project, items: [Item]) async throws {
        guard project.status == .active else { return }
        for item in items where item.kind == .finalSignOff && item.decision != nil {
            try Task.checkCancellation()
            try await FirebaseProjectCompletion.reconcile(
                projectID: project.id,
                studentID: item.milestone.studentID,
                receiptID: item.decision?.submissionID
            )
        }
    }

    struct Item: Identifiable, Sendable {
        let projectStatus: ProjectStatus
        let milestone: Milestone
        let submission: ProgressSubmission?
        let decision: PartnerProjectDecision?
        let proposalMilestoneID: String
        let proposalApproved: Bool
        var id: String { milestone.id }
        var kind: PartnerDecisionKind { milestone.stage == .launch ? .proposalApproval : .finalSignOff }
        var title: String { kind == .proposalApproval ? "Proposal approval" : "Final sign-off" }
        var ready: Bool {
            kind.requiresAction(projectStatus: projectStatus, milestoneStatus: milestone.status,
                                hasSubmission: submission != nil, hasDecision: decision != nil,
                                proposalApproved: proposalApproved)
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

    static func items(project: Project) async throws -> [Item] {
        let projectID = project.id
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
                let receipt = try await decision(submissionID: sid)
                proposalApproved = proposal?.get("status") as? String == "approved" &&
                    receipt?.kind == .proposalApproval && receipt?.milestoneID == proposal?.documentID
            }
            output.append(Item(projectStatus: project.status, milestone: milestone, submission: submission, decision: receipt,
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
                guard let status = team.get("status") as? String,
                      status == "active" || status == "completed" else {
                    throw LaunchProposalService.Failure("Partner decisions are unavailable for this project. Refresh and try again.")
                }
                if item.kind == .finalSignOff {
                    let proposal = try transaction.getDocument(db.collection("milestones").document(item.proposalMilestoneID))
                    guard proposal.get("status") as? String == "approved", let sid = proposal.get("currentSubmissionID") as? String else {
                        throw LaunchProposalService.Failure("The current proposal needs partner approval first.")
                    }
                    let approval = try transaction.getDocument(db.collection("partnerProjectDecisions").document(sid))
                    guard current.get("status") as? String == "approved",
                          approval.get("kind") as? String == "proposalApproval" else {
                        throw LaunchProposalService.Failure("Final sign-off needs proposal approval and academic approval of Demo & viva voce.")
                    }
                }
                let timestamp = FieldValue.serverTimestamp()
                let partnerName = signer.get("displayName") as? String ?? ""
                let projectTitle = team.get("title") as? String ?? ""
                let supervisorIDs = team.get("supervisorIDs") as? [String] ?? []
                transaction.setData([
                    "id": submission.id, "submissionID": submission.id, "milestoneID": item.id,
                    "projectID": item.milestone.projectID, "studentID": item.milestone.studentID,
                    "partnerID": uid, "partnerName": partnerName,
                    "kind": item.kind.rawValue, "feedback": note,
                    "proposalMilestoneID": item.proposalMilestoneID, "createdAt": timestamp
                ], forDocument: receipt)
                let recipients = PartnerDecisionNotificationContent.recipientIDs(
                    studentID: item.milestone.studentID, supervisorIDs: supervisorIDs, partnerID: uid
                )
                let notificationID = PartnerDecisionNotificationContent.notificationID(
                    submissionID: submission.id, kind: item.kind
                )
                let title = PartnerDecisionNotificationContent.title(for: item.kind)
                for recipientID in recipients {
                    let message = PartnerDecisionNotificationContent.message(
                        for: item.kind, partnerName: partnerName, projectTitle: projectTitle,
                        recipientIsStudent: recipientID == item.milestone.studentID
                    )
                    let notificationRef = db.collection("users").document(recipientID)
                        .collection("notifications").document(notificationID)
                    transaction.setData([
                        "id": notificationID,
                        "recipientID": recipientID,
                        "title": title,
                        "message": message,
                        "destination": NotificationDestination.submission.rawValue,
                        "recordID": item.id,
                        "createdAt": timestamp,
                        "readAt": NSNull()
                    ], forDocument: notificationRef)
                }
            } catch let failure { error?.pointee = failure as NSError }
            return nil
        }
        if item.kind == .finalSignOff {
            try await FirebaseProjectCompletion.reconcile(projectID: item.milestone.projectID,
                studentID: item.milestone.studentID, receiptID: submission.id)
        }
    }
}
