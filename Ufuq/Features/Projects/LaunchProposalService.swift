import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
enum LaunchProposalService {
    static let maximumSize = EncryptedPDFStore.maximumSize

    struct Reflection: Sendable {
        let completedWork: String
        let nextAction: String
        let individualContribution: String
    }

    static func submit(file: CVFile?, milestone: Milestone, reflection: Reflection? = nil,
                       launchID: String?, prerequisiteID: String? = nil, fieldResponses: [StageFieldResponse]? = nil) async throws {
        guard (file?.data.count ?? 0) <= maximumSize else { throw Failure("Choose a PDF of 7 MiB or smaller.") }
        let db = Firestore.firestore()
        let milestoneRef = db.collection("milestones").document(milestone.id)
        let projectRef = db.collection("projects").document(milestone.projectID)
        let submission = db.collection("progressSubmissions").document()
        let pdf = db.collection("launchProposalPDFs").document(submission.documentID)
        let sid = submission.documentID
        let asset: EncryptedPDFStore.CloudinaryAsset?
        if let file { asset = try await EncryptedPDFStore.upload(file.data, id: sid, folder: .proposals) } else { asset = nil }
        let initialProject = try await projectRef.getDocument(source: .server)
        guard let initialSupervisors = initialProject.data()?["supervisorIDs"] as? [String] else {
            throw Failure("Couldn’t load the project's supervisors.")
        }
        let notificationID = sid + "_submitted"
        var mutableNotificationRefs: [String: FirebaseFirestore.DocumentReference] = [:]
        for supervisorID in initialSupervisors where !supervisorID.isEmpty {
            mutableNotificationRefs[supervisorID] = db.collection("users").document(supervisorID)
                .collection("notifications").document(notificationID)
        }
        if !milestone.reviewerID.isEmpty {
            mutableNotificationRefs[milestone.reviewerID] = db.collection("users").document(milestone.reviewerID)
                .collection("notifications").document(notificationID)
        }
        let supervisorNotificationRefs = mutableNotificationRefs
        let timestamp = FieldValue.serverTimestamp()
        let selectedAt = Timestamp(date: Date())
        _ = try await db.runTransaction { @Sendable transaction, error in
            let db = Firestore.firestore()
            do {
                let snapshot = try transaction.getDocument(milestoneRef)
                let projectSnapshot = try transaction.getDocument(projectRef)
                let state = snapshot.data() ?? [:]
                let status = state["status"] as? String
                guard status == "inProgress" || status == "changesRequested" || status == "pendingReview" ||
                      status == "upcoming" else {
                    throw Failure("This stage is no longer open for submission.")
                }
                if status != "changesRequested", let currentID = state["currentSubmissionID"] as? String {
                    let approval = try transaction.getDocument(db.collection("partnerProjectDecisions").document(currentID))
                    guard !approval.exists else { throw Failure("This submission is locked because the industry partner has approved it.") }
                }
                var feedbackRecorded = status == "changesRequested" || state["feedbackRecorded"] as? Bool == true
                if !feedbackRecorded, let currentID = state["currentSubmissionID"] as? String {
                    let current = try transaction.getDocument(db.collection("progressSubmissions").document(currentID))
                    if let previousID = current.get("previousSubmissionID") as? String {
                        feedbackRecorded = try transaction.getDocument(db.collection("submissionReviews").document(previousID)).exists
                    }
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
                if let fieldResponses {
                    record["fieldResponses"] = fieldResponses.map { ["title": $0.title, "type": $0.type.rawValue, "text": $0.text] }
                    let text = fieldResponses.filter { $0.type == .text }.map(\.text)
                    record["completedWork"] = text.first ?? ""
                    record["individualContribution"] = text.count > 1 ? text[1] : ""
                    record["nextAction"] = text.count > 2 ? text[2] : ""
                }
                if let launchID { record["launchMilestoneID"] = launchID }
                if let prerequisiteID { record["prerequisiteMilestoneID"] = prerequisiteID }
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
                transaction.updateData(["status": "pendingReview", "currentSubmissionID": sid, "currentVersion": version, "feedbackRecorded": feedbackRecorded],
                                       forDocument: milestoneRef)

                let projectData = projectSnapshot.data() ?? [:]
                let rawTitle = projectData["title"] as? String ?? ""
                let projectTitle = rawTitle.isEmpty ? "your project" : rawTitle
                let supervisorIDs = projectData["supervisorIDs"] as? [String] ?? []
                let reviewerID = state["reviewerID"] as? String ?? ""
                guard reviewerID.isEmpty || supervisorIDs.contains(reviewerID) else {
                    throw Failure("The assigned reviewer is no longer a project supervisor.")
                }
                let rawRecipients = !reviewerID.isEmpty && supervisorIDs.contains(reviewerID) ? [reviewerID] : supervisorIDs
                var seenRecipients = Set<String>()
                let recipients = rawRecipients.filter { !$0.isEmpty && seenRecipients.insert($0).inserted }
                let stageLabel = Self.milestoneStageLabel(for: state["stage"] as? String ?? milestone.stage.rawValue)
                for recipientID in recipients {
                    guard let notificationRef = supervisorNotificationRefs[recipientID] else {
                        throw Failure("Project supervisors changed. Try submitting again.")
                    }
                    transaction.setData([
                        "id": notificationID,
                        "recipientID": recipientID,
                        "title": "New submission to review",
                        "message": "A student submitted \(stageLabel) for \(projectTitle).",
                        "destination": "submission",
                        "recordID": milestone.id,
                        "createdAt": timestamp,
                        "readAt": NSNull()
                    ], forDocument: notificationRef)
                }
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
        return try await submission(id: sid)
    }

    static func submission(id: String) async throws -> ProgressSubmission {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Failure("This submission identifier is missing.")
        }
        let document = try await Firestore.firestore()
            .collection("progressSubmissions")
            .document(trimmed)
            .getDocument(source: .server)
        let record = try document.data(as: ProgressSubmission.self)
        guard record.id == document.documentID else {
            throw Failure("This submission record has an invalid identifier.")
        }
        return record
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

    static func review(
        _ submission: ProgressSubmission,
        decision: ReviewDecision,
        feedback: String,
        requestedChanges: [String] = [],
        verifiedSkills: [SkillCluster] = []
    ) async throws {
        try await review(
            submissionID: submission.id,
            milestoneID: submission.milestoneID,
            projectID: submission.projectID,
            studentID: submission.studentID,
            decision: decision,
            feedback: feedback,
            requestedChanges: requestedChanges,
            verifiedSkills: verifiedSkills
        )
    }

    static func review(
        _ submission: ProgressSubmission,
        decision: ReviewDecision,
        feedback: String,
        selectedSkills: Set<SkillCluster>
    ) async throws {
        let verifiedSkills = decision == .approved
            ? SkillCluster.allCases.filter { selectedSkills.contains($0) } : []
        try await review(
            submissionID: submission.id,
            milestoneID: submission.milestoneID,
            projectID: submission.projectID,
            studentID: submission.studentID,
            decision: decision,
            feedback: feedback,
            requestedChanges: [],
            verifiedSkills: verifiedSkills
        )
    }

    static func review(
        submissionID: String,
        milestoneID: String,
        projectID: String,
        studentID: String,
        decision: ReviewDecision,
        feedback: String,
        requestedChanges: [String] = [],
        verifiedSkills: [SkillCluster] = []
    ) async throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw Failure("Sign in to review this submission.") }
        guard !submissionID.isEmpty, !milestoneID.isEmpty, !projectID.isEmpty, !studentID.isEmpty else {
            throw Failure("This submission is missing required identifiers.")
        }
        let note = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard note.count <= 5000, decision == .approved || !note.isEmpty else {
            throw Failure("Provide feedback of up to 5,000 characters when requesting a revision.")
        }

        let cleanedChanges: [String]
        let cleanedSkills: [String]
        switch decision {
        case .approved:
            cleanedChanges = []
            let skillSet = Set(verifiedSkills)
            cleanedSkills = SkillCluster.allCases.filter { skillSet.contains($0) }.map(\.rawValue)
        case .changesRequested:
            var seen: Set<String> = []
            var uniqueChanges: [String] = []
            for raw in requestedChanges {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                guard trimmed.count <= 300 else {
                    throw Failure("Each required change must be 300 characters or fewer.")
                }
                if seen.insert(trimmed.lowercased()).inserted {
                    uniqueChanges.append(trimmed)
                }
            }
            guard uniqueChanges.count <= 10 else {
                throw Failure("You can list up to 10 required changes per review.")
            }
            cleanedChanges = uniqueChanges
            cleanedSkills = []
        }

        let db = Firestore.firestore()
        let milestone = db.collection("milestones").document(milestoneID)
        let project = db.collection("projects").document(projectID)
        let review = db.collection("submissionReviews").document(submissionID)
        let notificationID = submissionID + "_reviewed"
        let notificationRef = db.collection("users").document(studentID)
            .collection("notifications").document(notificationID)
        let timestamp = FieldValue.serverTimestamp()
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let snapshot = try transaction.getDocument(milestone)
                let projectSnapshot = try transaction.getDocument(project)
                let state = snapshot.data() ?? [:]
                guard state["status"] as? String == "pendingReview",
                      state["currentSubmissionID"] as? String == submissionID else {
                    throw Failure("This revision has already been reviewed or replaced.")
                }
                var update: [String: Any] = ["status": decision.rawValue, "feedbackRecorded": true]
                if decision == .approved { update["approvedAt"] = timestamp }
                transaction.updateData(update, forDocument: milestone)
                transaction.setData([
                    "id": submissionID, "submissionID": submissionID, "reviewerID": uid,
                    "decision": decision.rawValue, "feedback": note, "requestedChanges": cleanedChanges,
                    "verifiedSkills": cleanedSkills, "createdAt": timestamp
                ], forDocument: review)

                if let stateStudentID = state["studentID"] as? String, stateStudentID != studentID {
                    throw Failure("This submission no longer matches its milestone student.")
                }
                let rawTitle = projectSnapshot.data()?["title"] as? String ?? ""
                let projectTitle = rawTitle.isEmpty ? "your project" : rawTitle
                let stageLabel = Self.milestoneStageLabel(for: state["stage"] as? String ?? "")
                let title = decision == .approved ? "Milestone approved" : "Revision requested"
                let message = decision == .approved
                    ? "Your \(stageLabel) submission for \(projectTitle) was approved."
                    : "Your supervisor requested changes on \(stageLabel) for \(projectTitle)."
                transaction.setData([
                    "id": notificationID,
                    "recipientID": studentID,
                    "title": title,
                    "message": message,
                    "destination": "submission",
                    "recordID": milestoneID,
                    "createdAt": timestamp,
                    "readAt": NSNull()
                ], forDocument: notificationRef)
            } catch let failure {
                error?.pointee = failure as NSError
            }
            return nil
        }
        if decision == .approved {
            // A final sign-off can precede approval of a pending earlier reflection.
            // Partner approvals retry reconciliation if the connection drops.
            try? await FirebaseProjectCompletion.reconcile(projectID: projectID, studentID: studentID)
        }
    }

    private nonisolated static func milestoneStageLabel(for rawStage: String) -> String {
        switch rawStage {
        case JourneyStage.launch.rawValue: "Project Proposal"
        case JourneyStage.orbit.rawValue: "Biweekly Reflection 1"
        case JourneyStage.firstContact.rawValue: "Biweekly Reflection 2"
        case JourneyStage.checkpoint.rawValue: "Biweekly Reflection 3"
        case JourneyStage.alignment.rawValue: "Biweekly Reflection 4"
        case JourneyStage.finalOrbit.rawValue: "Thesis & ES Reflection"
        case JourneyStage.landing.rawValue: "Demo · Viva Voce"
        default: "milestone"
        }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
