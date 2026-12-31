//
//  SupervisorDashboardService.swift
//  Ufuq
//
//  Created by Widad Mohamed on 03/12/2026.
//

import FirebaseFirestore
import Foundation
import Observation
import SwiftUI
import UfuqModels

// MARK: - Cross-Tab Refresh Synchronization

@MainActor
@Observable
final class SupervisorRefreshCenter {
    static let shared = SupervisorRefreshCenter()
    private(set) var revision = 0

    func notifyDataDidChange() {
        revision += 1
    }
}

// MARK: - Live Snapshot & Queue Models

enum SupervisionTone: Hashable {
    case review
    case revision
    case attention
    case active
    case approved
    case neutral
}

struct SupervisorQueueItem: Identifiable, Hashable {
    enum Category: String, CaseIterable, Hashable {
        case review = "Review"
        case followUp = "Follow-up"
    }

    enum Kind: Hashable {
        case needsReview
        case revision
        case overdue
    }

    let id: String
    let studentID: String
    var studentLabel: String
    let projectID: String
    let projectTitle: String
    let milestoneTitle: String
    let stageName: String
    let statusLabel: String
    let statusTone: SupervisionTone
    let detailsText: String
    let category: Category
    let kind: Kind
    let dueAt: Date?
    let submittedAt: Date?
    let instructions: String
    let moodleURL: URL?
    let submission: ProgressSubmissionSummary?
    let approvedMilestones: [ApprovedMilestoneSummary]
    let approvedMilestonesCount: Int
    let applicableMilestonesCount: Int

    var asAssignedStudentRecord: AssignedStudentRecord {
        AssignedStudentRecord(
            id: "\(projectID)#\(studentID)",
            studentID: studentID,
            studentLabel: studentLabel,
            projectID: projectID,
            projectTitle: projectTitle,
            statusLabel: statusLabel,
            statusTone: statusTone,
            supportingText: detailsText,
            actionKind: kind == .needsReview ? .moodle : .progress,
            currentMilestoneID: id,
            currentMilestoneStatus: milestoneStatus ?? (kind == .needsReview ? .pendingReview : (kind == .revision ? .changesRequested : nil)),
            currentMilestoneTitle: milestoneTitle,
            currentStageName: stageName,
            currentInstructions: instructions,
            currentDueAt: dueAt,
            moodleURL: moodleURL,
            latestSubmission: submission,
            revisions: revisions,
            previousSubmissionsCount: previousSubmissionsCount,
            approvedMilestones: approvedMilestones,
            approvedMilestonesCount: approvedMilestonesCount,
            applicableMilestonesCount: applicableMilestonesCount,
            missedMilestonesCount: kind == .overdue ? 1 : 0,
            priorityRank: kind == .needsReview ? 0 : (kind == .revision ? 1 : 2),
            previewFeedback: previewFeedback
        )
    }

    var milestoneStatus: MilestoneStatus? = nil
    var revisions: [ProgressSubmissionSummary] = []
    var previousSubmissionsCount: Int = 0
    var previewFeedback: [SubmissionReviewSummary] = []
}

struct ApprovedMilestoneSummary: Identifiable, Hashable {
    let id: String
    let title: String
    let stageName: String
    let approvedAt: Date?
    let dueAt: Date?
}

struct SubmissionReviewSummary: Identifiable, Hashable {
    let id: String
    let submissionID: String
    let decision: ReviewDecision
    let feedback: String
    let requestedChanges: [String]
    let verifiedSkills: [SkillCluster]
    let createdAt: Date

    init(
        id: String,
        submissionID: String,
        decision: ReviewDecision,
        feedback: String,
        requestedChanges: [String],
        verifiedSkills: [SkillCluster] = [],
        createdAt: Date
    ) {
        self.id = id
        self.submissionID = submissionID
        self.decision = decision
        self.feedback = feedback
        self.requestedChanges = requestedChanges
        self.verifiedSkills = verifiedSkills
        self.createdAt = createdAt
    }

    var decisionLabel: String {
        switch decision {
        case .approved:
            return "Approved"
        case .changesRequested:
            return "Changes requested"
        }
    }
}

enum SupervisorReviewFeedbackState: Equatable {
    case noSubmission
    case loading
    case loaded([SubmissionReviewSummary])
    case permissionDenied
    case failed(String)
}

struct SupervisorCheckInInfo: Hashable {
    let date: Date
    let platform: String
    let meetingURL: URL?
}

struct AssignedStudentRecord: Identifiable, Hashable {
    enum ActionKind: Hashable {
        case moodle
        case progress
    }

    let id: String
    let studentID: String
    var studentLabel: String
    let projectID: String
    let projectTitle: String
    let projectStatus: ProjectStatus
    let statusLabel: String
    let statusTone: SupervisionTone
    let supportingText: String
    let actionKind: ActionKind
    let currentMilestoneID: String?
    let currentMilestoneStatus: MilestoneStatus?
    let currentMilestoneTitle: String
    let currentStageName: String
    let currentInstructions: String
    let currentDueAt: Date?
    let moodleURL: URL?
    let latestSubmission: ProgressSubmissionSummary?
    let revisions: [ProgressSubmissionSummary]
    let previousSubmissionsCount: Int
    let approvedMilestones: [ApprovedMilestoneSummary]
    let approvedMilestonesCount: Int
    let applicableMilestonesCount: Int
    let missedMilestonesCount: Int
    let priorityRank: Int
    let previewFeedback: [SubmissionReviewSummary]

    var hasMissedUpdate: Bool {
        missedMilestonesCount > 0
    }

    var isPlacementComplete: Bool {
        projectStatus == .completed
    }

    /// Uses "Changes requested" on Student Progress Details while preserving "Revision" in compact Students rows.
    var detailStatusLabel: String {
        if isPlacementComplete {
            return "Completed"
        }
        if currentMilestoneStatus == .changesRequested || statusLabel == "Revision" {
            return "Changes requested"
        }
        return statusLabel
    }

    init(
        id: String,
        studentID: String,
        studentLabel: String,
        projectID: String,
        projectTitle: String,
        projectStatus: ProjectStatus = .active,
        statusLabel: String,
        statusTone: SupervisionTone,
        supportingText: String,
        actionKind: ActionKind,
        currentMilestoneID: String? = nil,
        currentMilestoneStatus: MilestoneStatus? = nil,
        currentMilestoneTitle: String,
        currentStageName: String,
        currentInstructions: String,
        currentDueAt: Date?,
        moodleURL: URL?,
        latestSubmission: ProgressSubmissionSummary?,
        revisions: [ProgressSubmissionSummary] = [],
        previousSubmissionsCount: Int = 0,
        approvedMilestones: [ApprovedMilestoneSummary],
        approvedMilestonesCount: Int,
        applicableMilestonesCount: Int,
        missedMilestonesCount: Int = 0,
        priorityRank: Int,
        previewFeedback: [SubmissionReviewSummary] = []
    ) {
        self.id = id
        self.studentID = studentID
        self.studentLabel = studentLabel
        self.projectID = projectID
        self.projectTitle = projectTitle
        self.projectStatus = projectStatus
        self.statusLabel = statusLabel
        self.statusTone = statusTone
        self.supportingText = supportingText
        self.actionKind = actionKind
        self.currentMilestoneID = currentMilestoneID
        self.currentMilestoneStatus = currentMilestoneStatus
        self.currentMilestoneTitle = currentMilestoneTitle
        self.currentStageName = currentStageName
        self.currentInstructions = currentInstructions
        self.currentDueAt = currentDueAt
        self.moodleURL = moodleURL
        self.latestSubmission = latestSubmission
        self.revisions = revisions
        self.previousSubmissionsCount = previousSubmissionsCount
        self.approvedMilestones = approvedMilestones
        self.approvedMilestonesCount = approvedMilestonesCount
        self.applicableMilestonesCount = applicableMilestonesCount
        self.missedMilestonesCount = missedMilestonesCount
        self.priorityRank = priorityRank
        self.previewFeedback = previewFeedback
    }
}

struct ProgressSubmissionSummary: Identifiable, Hashable {
    let id: String
    var fieldResponses: [StageFieldResponse]? = nil
    let version: Int
    let completedWork: String
    let nextAction: String
    let individualContribution: String
    let evidenceFiles: [EvidenceFileSummary]
    let imageCount: Int
    let skillCluster: SkillCluster?
    let skillReflection: String?
    let submittedAt: Date
    let previousSubmissionID: String?

    init(
        id: String = "",
        fieldResponses: [StageFieldResponse]? = nil,
        version: Int,
        completedWork: String,
        nextAction: String,
        individualContribution: String,
        evidenceFiles: [EvidenceFileSummary],
        imageCount: Int,
        skillCluster: SkillCluster? = nil,
        skillReflection: String? = nil,
        submittedAt: Date,
        previousSubmissionID: String? = nil
    ) {
        self.id = id
        self.fieldResponses = fieldResponses
        self.version = version
        self.completedWork = completedWork
        self.nextAction = nextAction
        self.individualContribution = individualContribution
        self.evidenceFiles = evidenceFiles
        self.imageCount = imageCount
        self.skillCluster = skillCluster
        self.skillReflection = skillReflection
        self.submittedAt = submittedAt
        self.previousSubmissionID = previousSubmissionID
    }
}

struct EvidenceFileSummary: Identifiable, Hashable {
    let id: String
    let fileName: String
    let byteCount: Int
    let contentType: String
    let uploadedAt: Date?

    init(
        id: String,
        fileName: String,
        byteCount: Int,
        contentType: String = "",
        uploadedAt: Date? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.byteCount = byteCount
        self.contentType = contentType
        self.uploadedAt = uploadedAt
    }

    var displayTitle: String {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Attached document" }
        let base = URL(fileURLWithPath: trimmed).deletingPathExtension().lastPathComponent
        return base.isEmpty ? trimmed : base
    }

    var shortFileTypeLabel: String {
        switch contentType.lowercased() {
        case "application/pdf":
            return "PDF"
        case "image/jpeg", "image/jpg":
            return "JPEG"
        case "image/png":
            return "PNG"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document":
            return "DOCX"
        case "application/msword":
            return "DOC"
        case "application/vnd.openxmlformats-officedocument.presentationml.presentation":
            return "PPTX"
        case "application/zip":
            return "ZIP"
        default:
            let ext = URL(fileURLWithPath: fileName).pathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
            return ext.isEmpty ? "File" : ext.uppercased()
        }
    }

    var formattedByteCount: String {
        ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
    }
}

struct SupervisionSnapshot {
    var assignedStudentCount: Int
    var roster: [String: FirebaseAcademicAccessService.RosterStudent]? = nil
    let pendingReviewCount: Int
    let followUpCount: Int
    let totalMilestonesCount: Int
    let nextCheckpointDate: Date?
    var queueItems: [SupervisorQueueItem]
    var assignedStudents: [AssignedStudentRecord]
    var warnings: [String] = []
    var isLoadingDetails = false

    /// Count of overdue unsubmitted milestones (distinguished from submissions awaiting review and revisions).
    var missedUpdateCount: Int {
        queueItems.filter { $0.kind == .overdue }.count
    }

    /// Count of assigned students with at least one overdue unsubmitted milestone.
    var studentsWithMissedUpdatesCount: Int {
        assignedStudents.filter(\.hasMissedUpdate).count
    }
}

// MARK: - Shared Moodle Detail Payload

struct SupervisorMoodleItem: Hashable {
    let projectID: String
    let studentID: String
    let milestoneID: String?
    let milestoneStatus: MilestoneStatus?
    let studentLabel: String
    let projectTitle: String
    let stageName: String
    let milestoneTitle: String
    let statusLabel: String
    let statusTone: SupervisionTone
    let statusHeadline: String
    let detailsText: String
    let dueAt: Date?
    let moodleURL: URL?
    let submission: ProgressSubmissionSummary?
    let revisions: [ProgressSubmissionSummary]
    let previewFeedbackBySubmissionID: [String: [SubmissionReviewSummary]]

    init(
        projectID: String = "",
        studentID: String = "",
        milestoneID: String? = nil,
        milestoneStatus: MilestoneStatus? = nil,
        studentLabel: String,
        projectTitle: String,
        stageName: String,
        milestoneTitle: String,
        statusLabel: String,
        statusTone: SupervisionTone,
        statusHeadline: String,
        detailsText: String,
        dueAt: Date? = nil,
        moodleURL: URL?,
        submission: ProgressSubmissionSummary?,
        revisions: [ProgressSubmissionSummary] = [],
        previewFeedbackBySubmissionID: [String: [SubmissionReviewSummary]] = [:]
    ) {
        self.projectID = projectID
        self.studentID = studentID
        self.milestoneID = milestoneID
        self.milestoneStatus = milestoneStatus
        self.studentLabel = studentLabel
        self.projectTitle = projectTitle
        self.stageName = stageName
        self.milestoneTitle = milestoneTitle
        self.statusLabel = statusLabel
        self.statusTone = statusTone
        self.statusHeadline = statusHeadline
        self.detailsText = detailsText
        self.dueAt = dueAt
        self.moodleURL = moodleURL
        self.submission = submission
        if !revisions.isEmpty {
            self.revisions = revisions
        } else if let submission {
            self.revisions = [submission]
        } else {
            self.revisions = []
        }
        self.previewFeedbackBySubmissionID = previewFeedbackBySubmissionID
    }

    init(queueItem: SupervisorQueueItem) {
        let groupedPreviewFeedback = Dictionary(grouping: queueItem.previewFeedback, by: \.submissionID)
        let resolvedStatus: MilestoneStatus? = switch queueItem.kind {
        case .needsReview: .pendingReview
        case .revision: .changesRequested
        case .overdue: nil
        }
        self.init(
            projectID: queueItem.projectID,
            studentID: queueItem.studentID,
            milestoneID: queueItem.id,
            milestoneStatus: resolvedStatus,
            studentLabel: queueItem.studentLabel,
            projectTitle: queueItem.projectTitle,
            stageName: queueItem.stageName,
            milestoneTitle: queueItem.milestoneTitle,
            statusLabel: queueItem.kind == .revision ? "Changes requested" : queueItem.statusLabel,
            statusTone: queueItem.statusTone,
            statusHeadline: queueItem.kind == .needsReview
                ? "Pending supervisor review"
                : "Changes requested",
            detailsText: queueItem.detailsText,
            dueAt: queueItem.dueAt,
            moodleURL: queueItem.moodleURL,
            submission: queueItem.submission,
            revisions: queueItem.revisions,
            previewFeedbackBySubmissionID: groupedPreviewFeedback
        )
    }

    init(student: AssignedStudentRecord) {
        let groupedPreviewFeedback = Dictionary(grouping: student.previewFeedback, by: \.submissionID)
        self.init(
            projectID: student.projectID,
            studentID: student.studentID,
            milestoneID: student.currentMilestoneID,
            milestoneStatus: student.currentMilestoneStatus,
            studentLabel: student.studentLabel,
            projectTitle: student.projectTitle,
            stageName: student.currentStageName,
            milestoneTitle: student.currentMilestoneTitle,
            statusLabel: student.detailStatusLabel,
            statusTone: student.statusTone,
            statusHeadline: student.actionKind == .moodle
                ? "Pending supervisor review"
                : student.detailStatusLabel,
            detailsText: student.supportingText,
            dueAt: student.currentDueAt,
            moodleURL: student.moodleURL,
            submission: student.latestSubmission,
            revisions: student.revisions,
            previewFeedbackBySubmissionID: groupedPreviewFeedback
        )
    }
}

// MARK: - Local Review Decision Validation (Phase 3A)

struct SupervisorReviewDecisionDraft: Equatable {
    let decision: ReviewDecision
    let feedback: String
    let requestedChanges: [String]
    let verifiedSkills: [SkillCluster]
}

enum SupervisorReviewValidationError: LocalizedError, Equatable {
    case emptyFeedback
    case feedbackTooLong(limit: Int)
    case missingRequestedChanges
    case tooManyRequestedChanges(limit: Int)
    case requestedChangeTooLong(limit: Int)

    var errorDescription: String? {
        switch self {
        case .emptyFeedback:
            return "Enter supervisor feedback before submitting a review decision."
        case .feedbackTooLong(let limit):
            return "Supervisor feedback must be \(limit) characters or fewer."
        case .missingRequestedChanges:
            return "Add at least one required change when requesting revisions."
        case .tooManyRequestedChanges(let limit):
            return "You can list up to \(limit) required changes per review."
        case .requestedChangeTooLong(let limit):
            return "Each required change must be \(limit) characters or fewer."
        }
    }
}

enum SupervisorReviewValidator {
    static let maxFeedbackLength = 5_000
    static let maxRequestedChangesCount = 10
    static let maxRequestedChangeLength = 300

    static func validate(
        decision: ReviewDecision,
        rawFeedback: String,
        rawRequestedChanges: [String],
        pendingChangeInput: String = "",
        selectedSkills: [SkillCluster]
    ) -> Result<SupervisorReviewDecisionDraft, SupervisorReviewValidationError> {
        let feedback = rawFeedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !feedback.isEmpty else {
            return .failure(.emptyFeedback)
        }
        guard feedback.count <= maxFeedbackLength else {
            return .failure(.feedbackTooLong(limit: maxFeedbackLength))
        }

        switch decision {
        case .approved:
            let uniqueSkills = deduplicatedSkills(selectedSkills)
            return .success(
                SupervisorReviewDecisionDraft(
                    decision: .approved,
                    feedback: feedback,
                    requestedChanges: [],
                    verifiedSkills: uniqueSkills
                )
            )

        case .changesRequested:
            var combined = rawRequestedChanges
            let pendingTrimmed = pendingChangeInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !pendingTrimmed.isEmpty {
                combined.append(pendingTrimmed)
            }

            var seen: Set<String> = []
            var cleanedChanges: [String] = []
            for item in combined {
                let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                guard trimmed.count <= maxRequestedChangeLength else {
                    return .failure(.requestedChangeTooLong(limit: maxRequestedChangeLength))
                }
                let key = trimmed.lowercased()
                if seen.insert(key).inserted {
                    cleanedChanges.append(trimmed)
                }
            }

            guard !cleanedChanges.isEmpty else {
                return .failure(.missingRequestedChanges)
            }
            guard cleanedChanges.count <= maxRequestedChangesCount else {
                return .failure(.tooManyRequestedChanges(limit: maxRequestedChangesCount))
            }

            // Exclude verified skills when requesting changes.
            return .success(
                SupervisorReviewDecisionDraft(
                    decision: .changesRequested,
                    feedback: feedback,
                    requestedChanges: cleanedChanges,
                    verifiedSkills: []
                )
            )
        }
    }

    static func deduplicatedSkills(_ skills: [SkillCluster]) -> [SkillCluster] {
        let uniqueSet = Set(skills)
        return SkillCluster.allCases.filter { uniqueSet.contains($0) }
    }
}

// MARK: - Progress Update Requests (Priority 3)

struct SupervisorProgressUpdateRequestRecord: Equatable, Hashable {
    static let cooldownInterval: TimeInterval = 24 * 60 * 60
    static let maxRequestsPerMilestone = 5

    let id: String
    let projectID: String
    let milestoneID: String
    let studentID: String
    let requestedBy: String
    let requestCount: Int
    let lastRequestedAt: Date
    let lastNotificationID: String
    let createdAt: Date

    var hasReachedLimit: Bool {
        requestCount >= Self.maxRequestsPerMilestone
    }

    var nextAvailableAt: Date {
        lastRequestedAt.addingTimeInterval(Self.cooldownInterval)
    }

    func isCoolingDown(at now: Date = Date()) -> Bool {
        !hasReachedLimit && now < nextAvailableAt
    }
}

@MainActor
final class SupervisorProgressUpdateRequestService {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { self.errorDescription = message }
    }

    func fetchRequest(projectID: String, milestoneID: String) async throws -> SupervisorProgressUpdateRequestRecord? {
        guard FirebaseBootstrap.status == .ready else {
            throw Failure("Firebase is not configured on this device.")
        }
        guard !projectID.isEmpty, !milestoneID.isEmpty else { return nil }
        let doc = try await Firestore.firestore()
            .collection("projects").document(projectID)
            .collection("progressUpdateRequests").document(milestoneID)
            .getDocument(source: .server)
        guard doc.exists else { return nil }
        return Self.decode(doc)
    }

    func sendRequest(
        projectID: String,
        projectTitle: String,
        milestoneID: String,
        studentID: String,
        supervisorUID: String
    ) async throws -> SupervisorProgressUpdateRequestRecord {
        guard FirebaseBootstrap.status == .ready else {
            throw Failure("Firebase is not configured on this device.")
        }
        guard !projectID.isEmpty, !milestoneID.isEmpty, !studentID.isEmpty, !supervisorUID.isEmpty else {
            throw Failure("Missing student or milestone details for this progress update request.")
        }

        let db = Firestore.firestore()
        let milestoneRef = db.collection("milestones").document(milestoneID)
        let projectRef = db.collection("projects").document(projectID)
        let trackerRef = projectRef.collection("progressUpdateRequests").document(milestoneID)
        let now = Date()
        let timestamp = FieldValue.serverTimestamp()
        let maxRequests = SupervisorProgressUpdateRequestRecord.maxRequestsPerMilestone
        let cooldown = SupervisorProgressUpdateRequestRecord.cooldownInterval
        let notificationRefs = (1...maxRequests).map { count in
            db.collection("users").document(studentID)
                .collection("notifications").document("\(milestoneID)_reminder_\(count)")
        }

        let result = try await db.runTransaction { @Sendable transaction, errorPointer in
            let milestoneSnap: DocumentSnapshot
            let projectSnap: DocumentSnapshot
            let trackerSnap: DocumentSnapshot
            do {
                milestoneSnap = try transaction.getDocument(milestoneRef)
                projectSnap = try transaction.getDocument(projectRef)
                trackerSnap = try transaction.getDocument(trackerRef)
            } catch let error as NSError {
                errorPointer?.pointee = error
                return nil
            }

            let milestoneData = milestoneSnap.data() ?? [:]
            guard milestoneSnap.exists,
                  milestoneData["id"] as? String == milestoneID,
                  milestoneData["projectID"] as? String == projectID,
                  milestoneData["studentID"] as? String == studentID else {
                errorPointer?.pointee = Self.nsError("This milestone could not be verified.")
                return nil
            }

            let statusRaw = milestoneData["status"] as? String ?? ""
            switch statusRaw {
            case MilestoneStatus.pendingReview.rawValue:
                errorPointer?.pointee = Self.nsError("This student has already submitted an update awaiting your review.")
                return nil
            case MilestoneStatus.inProgress.rawValue,
                 MilestoneStatus.upcoming.rawValue,
                 MilestoneStatus.changesRequested.rawValue:
                break
            default:
                errorPointer?.pointee = Self.nsError("Progress update requests are only available for open milestones.")
                return nil
            }

            let resolvedProjectTitle: String = {
                if let serverTitle = (projectSnap.data()?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !serverTitle.isEmpty {
                    return serverTitle
                }
                let fallback = projectTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                return fallback.isEmpty ? "your project" : fallback
            }()

            let nextCount: Int
            let existingCreatedAt: Timestamp?
            if trackerSnap.exists, let data = trackerSnap.data() {
                let currentCount = data["requestCount"] as? Int ?? 0
                guard currentCount >= 1, currentCount < maxRequests else {
                    errorPointer?.pointee = Self.nsError("You have reached the maximum of \(maxRequests) reminders for this milestone.")
                    return nil
                }
                if let lastTS = data["lastRequestedAt"] as? Timestamp {
                    let nextAllowed = lastTS.dateValue().addingTimeInterval(cooldown)
                    if now < nextAllowed {
                        errorPointer?.pointee = Self.nsError("A reminder was already sent recently. You can send another after \(nextAllowed.formatted(date: .abbreviated, time: .shortened)).")
                        return nil
                    }
                }
                nextCount = currentCount + 1
                existingCreatedAt = data["createdAt"] as? Timestamp
            } else {
                nextCount = 1
                existingCreatedAt = nil
            }

            let notificationID = "\(milestoneID)_reminder_\(nextCount)"
            let notificationRef = notificationRefs[nextCount - 1]
            let stageLabel = Self.ruleStageLabel(for: milestoneData["stage"] as? String ?? "")
            let message = "Your supervisor requested a progress update on \(stageLabel) for \(resolvedProjectTitle)."

            if trackerSnap.exists {
                transaction.updateData([
                    "requestedBy": supervisorUID,
                    "requestCount": nextCount,
                    "lastRequestedAt": timestamp,
                    "lastNotificationID": notificationID,
                    "createdAt": existingCreatedAt ?? timestamp
                ], forDocument: trackerRef)
            } else {
                transaction.setData([
                    "id": milestoneID,
                    "projectID": projectID,
                    "milestoneID": milestoneID,
                    "studentID": studentID,
                    "requestedBy": supervisorUID,
                    "requestCount": nextCount,
                    "lastRequestedAt": timestamp,
                    "lastNotificationID": notificationID,
                    "createdAt": timestamp
                ], forDocument: trackerRef)
            }

            transaction.setData([
                "id": notificationID,
                "recipientID": studentID,
                "title": "Progress update requested",
                "message": message,
                "destination": NotificationDestination.milestone.rawValue,
                "recordID": milestoneID,
                "createdAt": timestamp,
                "readAt": NSNull()
            ], forDocument: notificationRef)

            return nextCount
        }

        let committedCount = (result as? Int) ?? 1
        if let refreshed = try? await fetchRequest(projectID: projectID, milestoneID: milestoneID) {
            return refreshed
        }
        return SupervisorProgressUpdateRequestRecord(
            id: milestoneID,
            projectID: projectID,
            milestoneID: milestoneID,
            studentID: studentID,
            requestedBy: supervisorUID,
            requestCount: committedCount,
            lastRequestedAt: now,
            lastNotificationID: "\(milestoneID)_reminder_\(committedCount)",
            createdAt: now
        )
    }

    private nonisolated static func decode(_ doc: DocumentSnapshot) -> SupervisorProgressUpdateRequestRecord? {
        guard let data = doc.data(),
              let id = data["id"] as? String,
              let projectID = data["projectID"] as? String,
              let milestoneID = data["milestoneID"] as? String,
              let studentID = data["studentID"] as? String,
              let requestedBy = data["requestedBy"] as? String,
              let requestCount = data["requestCount"] as? Int,
              let lastRequestedTS = data["lastRequestedAt"] as? Timestamp,
              let lastNotificationID = data["lastNotificationID"] as? String else {
            return nil
        }
        let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() ?? lastRequestedTS.dateValue()
        return SupervisorProgressUpdateRequestRecord(
            id: id,
            projectID: projectID,
            milestoneID: milestoneID,
            studentID: studentID,
            requestedBy: requestedBy,
            requestCount: requestCount,
            lastRequestedAt: lastRequestedTS.dateValue(),
            lastNotificationID: lastNotificationID,
            createdAt: createdAt
        )
    }

    private nonisolated static func ruleStageLabel(for stageRaw: String) -> String {
        switch stageRaw {
        case "launch": "Project Proposal"
        case "orbit": "Biweekly Reflection 1"
        case "firstContact": "Biweekly Reflection 2"
        case "checkpoint": "Biweekly Reflection 3"
        case "alignment": "Biweekly Reflection 4"
        case "finalOrbit": "Thesis & ES Reflection"
        case "landing": "Demo · Viva Voce"
        default: "milestone"
        }
    }

    private nonisolated static func nsError(_ message: String) -> NSError {
        NSError(
            domain: "SupervisorProgressUpdateRequestService",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

// MARK: - Firestore Service

@MainActor
final class SupervisorDashboardService {
    private let projectService = FirebaseProjectService()

    static func displayName(for authentication: AuthenticatedSession, isDemo: Bool) -> String {
        #if DEBUG
        if isDemo {
            return "Dr House"
        }
        #endif
        let name = authentication.account?.displayName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Academic supervisor" : name
    }

    func fetchSnapshot(uid: String, publish: (SupervisionSnapshot) -> Void = { _ in }) async throws -> SupervisionSnapshot {
        let projects = try await projectService.projects(uid: uid, role: .supervisor)
        let roster = try? await FirebaseAcademicAccessService().supervisedStudents(uid: uid)
        try Task.checkCancellation()
        func combined(_ data: SupervisorDataSnapshot) -> SupervisionSnapshot {
            var result = self.snapshot(from: data)
            result.roster = roster
            if let roster {
                result.assignedStudentCount = roster.count
            } else {
                result.warnings.append("Assigned student count unavailable. Pull to refresh.")
            }
            return result
        }
        let data = try await SupervisorDataLoader.load(
            projects: projects,
            names: { try await self.fetchStudentNames(project: $0) },
            milestones: { try await self.projectService.milestones(projectID: $0.id, uid: uid, role: .supervisor) },
            submissions: { try await self.fetchSubmittedRevisions(projectID: $0.id) },
            publish: { publish(combined($0)) }
        )
        return combined(data)
    }

    private func fetchStudentNames(project: Project) async throws -> [String: String] {
        // The scoped collection contains only trusted displayName projections.
        var names: [String: String] = [:]
        for studentID in Set(project.studentIDs) {
            do {
                let document = try await Firestore.firestore().collection("projects").document(project.id)
                    .collection("studentDisplay").document(studentID).getDocument(source: .server)
                if let display = try? document.data(as: StudentDisplay.self) {
                    names[studentID] = display.displayName
                }
            } catch {
                try Task.checkCancellation()
                // Missing/unreadable names do not discard other resolved students.
            }
        }
        return names
    }

    func fetchSubmissionReviews(
        submissionID: String,
        projectID: String,
        milestoneID: String?
    ) async -> SupervisorReviewFeedbackState {
        let trimmedSubmissionID = submissionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSubmissionID.isEmpty,
              !projectID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .noSubmission
        }
        guard FirebaseBootstrap.status == .ready else {
            return .failed("Firebase is not configured.")
        }

        do {
            // Query constrained by authorized submissionID per firestore.rules (/submissionReviews/{id}).
            let result = try await Firestore.firestore()
                .collection("submissionReviews")
                .whereField("submissionID", isEqualTo: trimmedSubmissionID)
                .getDocuments(source: .server)

            let reviews: [SubmissionReviewSummary] = try result.documents.map { document in
                let review = try document.data(as: SubmissionReview.self)
                guard review.id == document.documentID,
                      review.submissionID == trimmedSubmissionID else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                return SubmissionReviewSummary(
                    id: review.id,
                    submissionID: review.submissionID,
                    decision: review.decision,
                    feedback: review.feedback.trimmingCharacters(in: .whitespacesAndNewlines),
                    requestedChanges: review.requestedChanges
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty },
                    verifiedSkills: review.verifiedSkills,
                    createdAt: review.createdAt
                )
            }
            .sorted { $0.createdAt > $1.createdAt }

            _ = milestoneID
            return .loaded(reviews)
        } catch {
            if Task.isCancelled {
                return .loading
            }
            let nsError = error as NSError
            if nsError.domain == FirestoreErrorDomain,
               FirestoreErrorCode.Code(rawValue: nsError.code) == .permissionDenied {
                return .permissionDenied
            }
            return .failed(error.localizedDescription)
        }
    }

    private func snapshot(from data: SupervisorDataSnapshot) -> SupervisionSnapshot {
        var latest: [String: ProgressSubmission] = [:]
        var revisionsByMilestone: [String: [ProgressSubmissionSummary]] = [:]
        let grouped = Dictionary(grouping: data.submissions, by: \.milestoneID)
        for (milestoneID, rawSubmissions) in grouped {
            let ordered = rawSubmissions.sorted { lhs, rhs in
                if lhs.version != rhs.version {
                    return lhs.version > rhs.version
                }
                let lhsDate = lhs.submittedAt ?? lhs.createdAt
                let rhsDate = rhs.submittedAt ?? rhs.createdAt
                if lhsDate != rhsDate {
                    return lhsDate > rhsDate
                }
                return lhs.id > rhs.id
            }
            if let newest = ordered.first {
                latest[milestoneID] = newest
            }
            revisionsByMilestone[milestoneID] = ordered.compactMap(Self.makeSubmissionSummary)
        }
        var result = buildSnapshot(
            assignedStudentCount: Set(data.projects.flatMap(\.studentIDs)).count,
            projects: data.projects,
            projectsByID: Dictionary(uniqueKeysWithValues: data.projects.map { ($0.id, $0) }),
            milestones: data.milestones,
            latestSubmissions: latest,
            revisionsByMilestone: revisionsByMilestone,
            names: data.names,
            loadingProjects: data.loadingProjectIDs,
            unavailableProjects: data.unavailableProjectIDs
        )
        result.warnings = Array(Set(data.warnings)).sorted()
        result.isLoadingDetails = !data.loadingProjectIDs.isEmpty || !data.loadingSubmissionProjectIDs.isEmpty
        return result
    }

    private func fetchSubmittedRevisions(projectID: String) async throws -> [ProgressSubmission] {
        let result = try await Firestore.firestore()
            .collection("progressSubmissions")
            .whereField("projectID", isEqualTo: projectID)
            .getDocuments(source: .server)

        return try result.documents.compactMap { document in
            // Ignore drafts before decoding fields that may intentionally be incomplete.
            guard let submittedAt = document.data()["submittedAt"], !(submittedAt is NSNull) else { return nil }
            let submission = try document.data(as: ProgressSubmission.self)
            guard submission.id == document.documentID,
                  submission.projectID == projectID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            // Draft submissions have nil submittedAt per DATA_MODEL.md.
            guard submission.submittedAt != nil else { return nil }
            return submission
        }
    }

    static func actionableMilestones(_ milestones: [Milestone], at now: Date) -> [Milestone] {
        var seenIDs: Set<String> = []
        return milestones.filter { milestone in
            guard seenIDs.insert(milestone.id).inserted else { return false }
            if milestone.status == .pendingReview || milestone.status == .changesRequested {
                return true
            }
            if milestone.status == .inProgress || milestone.status == .upcoming,
               let dueAt = milestone.dueAt,
               dueAt < now {
                return true
            }
            return false
        }
    }

    private func buildSnapshot(
        assignedStudentCount: Int,
        projects: [Project],
        projectsByID: [String: Project],
        milestones: [Milestone],
        latestSubmissions: [String: ProgressSubmission],
        revisionsByMilestone: [String: [ProgressSubmissionSummary]],
        names: [String: String], loadingProjects: Set<String>, unavailableProjects: Set<String>
    ) -> SupervisionSnapshot {
        let now = Date()
        let pendingReviewCount = milestones.filter { $0.status == .pendingReview }.count

        let nextCheckpointDate = milestones
            .filter { $0.dueAt != nil && $0.status != .approved && $0.status != .notApplicable }
            .compactMap(\.dueAt)
            .min()

        let milestonesByProjectAndStudent = Dictionary(grouping: milestones) {
            "\($0.projectID)#\($0.studentID)"
        }

        let actionableMilestones = Self.actionableMilestones(milestones, at: now)

        let queueItems: [SupervisorQueueItem] = actionableMilestones.map { milestone in
            let projectTitle = projectsByID[milestone.projectID]?.title ?? "Assigned project"
            let studentKey = "\(milestone.projectID)#\(milestone.studentID)"
            let studentMilestones = milestonesByProjectAndStudent[studentKey] ?? []
            let applicable = studentMilestones.filter { $0.status != .notApplicable }
            let approved = applicable.filter { $0.status == .approved }
            let approvedSummaries = approved
                .sorted { ($0.approvedAt ?? $0.dueAt ?? .distantPast) > ($1.approvedAt ?? $1.dueAt ?? .distantPast) }
                .map {
                    ApprovedMilestoneSummary(
                        id: $0.id,
                        title: $0.stage.workspaceTitle,
                        stageName: $0.stage.workspaceName,
                        approvedAt: $0.approvedAt,
                        dueAt: $0.dueAt
                    )
                }
            let submissionSummary = Self.makeSubmissionSummary(latestSubmissions[milestone.id])

            let kind: SupervisorQueueItem.Kind
            let category: SupervisorQueueItem.Category
            let statusLabel: String
            let statusTone: SupervisionTone

            switch milestone.status {
            case .pendingReview:
                kind = .needsReview
                category = .review
                statusLabel = "Needs review"
                statusTone = .review
            case .changesRequested:
                kind = .revision
                category = .followUp
                statusLabel = "Revision"
                statusTone = .revision
            default:
                kind = .overdue
                category = .followUp
                statusLabel = "Missed update"
                statusTone = .attention
            }

            let detailsText = makeDetailsText(
                milestone: milestone,
                submission: submissionSummary
            )

            return SupervisorQueueItem(
                id: milestone.id,
                studentID: milestone.studentID,
                studentLabel: names[studentKey] ?? "Assigned student",
                projectID: milestone.projectID,
                projectTitle: projectTitle,
                milestoneTitle: milestone.stage.workspaceTitle,
                stageName: milestone.stage.workspaceName,
                statusLabel: statusLabel,
                statusTone: statusTone,
                detailsText: detailsText,
                category: category,
                kind: kind,
                dueAt: milestone.dueAt,
                submittedAt: submissionSummary?.submittedAt,
                instructions: milestone.instructions,
                moodleURL: Self.validHTTPSURL(milestone.moodleURL),
                submission: submissionSummary,
                approvedMilestones: approvedSummaries,
                approvedMilestonesCount: approved.count,
                applicableMilestonesCount: applicable.count,
                milestoneStatus: milestone.status,
                revisions: revisionsByMilestone[milestone.id] ?? [],
                previousSubmissionsCount: max(0, (revisionsByMilestone[milestone.id]?.count ?? 0) - 1)
            )
        }
        .sorted { lhs, rhs in
            if lhs.category != rhs.category {
                return lhs.category == .review
            }
            let lhsDate = lhs.dueAt ?? lhs.submittedAt ?? .distantFuture
            let rhsDate = rhs.dueAt ?? rhs.submittedAt ?? .distantFuture
            if lhsDate != rhsDate {
                return lhsDate < rhsDate
            }
            return lhs.studentID < rhs.studentID
        }

        let followUpCount = queueItems.filter { $0.category == .followUp }.count

        let assignedStudents = buildAssignedStudents(
            projects: projects,
            milestonesByProjectAndStudent: milestonesByProjectAndStudent,
            latestSubmissions: latestSubmissions,
            revisionsByMilestone: revisionsByMilestone,
            names: names,
            loadingProjects: loadingProjects,
            unavailableProjects: unavailableProjects
        )

        return SupervisionSnapshot(
            assignedStudentCount: assignedStudentCount,
            pendingReviewCount: pendingReviewCount,
            followUpCount: followUpCount,
            totalMilestonesCount: milestones.count,
            nextCheckpointDate: nextCheckpointDate,
            queueItems: queueItems,
            assignedStudents: assignedStudents
        )
    }

    private func buildAssignedStudents(
        projects: [Project],
        milestonesByProjectAndStudent: [String: [Milestone]],
        latestSubmissions: [String: ProgressSubmission],
        revisionsByMilestone: [String: [ProgressSubmissionSummary]],
        names: [String: String], loadingProjects: Set<String>, unavailableProjects: Set<String>
    ) -> [AssignedStudentRecord] {
        let now = Date()
        var seenKeys: Set<String> = []
        var records: [AssignedStudentRecord] = []

        for project in projects {
            for studentID in project.studentIDs {
                let key = "\(project.id)#\(studentID)"
                guard seenKeys.insert(key).inserted else { continue }

                let studentMilestones = (milestonesByProjectAndStudent[key] ?? [])
                    .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
                let applicable = studentMilestones.filter { $0.status != .notApplicable }
                let approved = applicable.filter { $0.status == .approved }
                let missedCount = project.status == .active
                    ? applicable.filter {
                        ($0.status == .inProgress || $0.status == .upcoming) && ($0.dueAt ?? .distantFuture) < now
                    }.count
                    : 0
                let approvedSummaries = approved
                    .sorted { ($0.approvedAt ?? $0.dueAt ?? .distantPast) > ($1.approvedAt ?? $1.dueAt ?? .distantPast) }
                    .map {
                        ApprovedMilestoneSummary(
                            id: $0.id,
                            title: $0.stage.workspaceTitle,
                            stageName: $0.stage.workspaceName,
                            approvedAt: $0.approvedAt,
                            dueAt: $0.dueAt
                        )
                    }

                let focus = selectFocusMilestone(
                    from: studentMilestones,
                    projectStatus: project.status,
                    approvedCount: approved.count,
                    applicableCount: applicable.count,
                    now: now,
                    latestSubmissions: latestSubmissions
                )

                let isProjectLoading = loadingProjects.contains(project.id)
                let isProjectUnavailable = unavailableProjects.contains(project.id)
                let isPlacementComplete = project.status == .completed && !isProjectLoading && !isProjectUnavailable

                records.append(
                    AssignedStudentRecord(
                        id: key,
                        studentID: studentID,
                        studentLabel: names[key] ?? "Assigned student",
                        projectID: project.id,
                        projectTitle: project.title,
                        projectStatus: project.status,
                        statusLabel: isProjectLoading ? "Loading progress" : isProjectUnavailable ? "Progress unavailable" : focus.statusLabel,
                        statusTone: isProjectUnavailable ? .attention : focus.tone,
                        supportingText: isProjectLoading ? "Loading milestone details…" : isProjectUnavailable ? "Your student assignment is available. Pull to refresh to retry progress." : focus.supportingText,
                        actionKind: focus.actionKind,
                        currentMilestoneID: focus.milestone?.id,
                        currentMilestoneStatus: focus.milestone?.status,
                        currentMilestoneTitle: isPlacementComplete
                            ? "Placement complete"
                            : (focus.milestone?.stage.workspaceTitle ?? (isProjectLoading ? "Loading progress" : isProjectUnavailable ? "Progress unavailable" : "No milestones assigned")),
                        currentStageName: focus.milestone?.stage.workspaceName ?? "Project",
                        currentInstructions: focus.milestone?.instructions ?? "",
                        currentDueAt: isPlacementComplete ? nil : focus.milestone?.dueAt,
                        moodleURL: Self.validHTTPSURL(focus.milestone?.moodleURL),
                        latestSubmission: focus.submission,
                        revisions: focus.milestone.map { revisionsByMilestone[$0.id] ?? [] } ?? [],
                        previousSubmissionsCount: focus.milestone.map { max(0, (revisionsByMilestone[$0.id]?.count ?? 0) - 1) } ?? 0,
                        approvedMilestones: approvedSummaries,
                        approvedMilestonesCount: approved.count,
                        applicableMilestonesCount: applicable.count,
                        missedMilestonesCount: missedCount,
                        priorityRank: focus.priorityRank
                    )
                )
            }
        }

        return records.sorted { lhs, rhs in
            if lhs.priorityRank != rhs.priorityRank {
                return lhs.priorityRank < rhs.priorityRank
            }
            let lhsDate = lhs.currentDueAt ?? .distantFuture
            let rhsDate = rhs.currentDueAt ?? .distantFuture
            if lhsDate != rhsDate {
                return lhsDate < rhsDate
            }
            if lhs.projectTitle != rhs.projectTitle {
                return lhs.projectTitle.localizedCaseInsensitiveCompare(rhs.projectTitle) == .orderedAscending
            }
            return lhs.studentID < rhs.studentID
        }
    }

    private func selectFocusMilestone(
        from milestones: [Milestone],
        projectStatus: ProjectStatus,
        approvedCount: Int,
        applicableCount: Int,
        now: Date,
        latestSubmissions: [String: ProgressSubmission]
    ) -> (
        milestone: Milestone?,
        submission: ProgressSubmissionSummary?,
        statusLabel: String,
        tone: SupervisionTone,
        supportingText: String,
        actionKind: AssignedStudentRecord.ActionKind,
        priorityRank: Int
    ) {
        if let pending = milestones.first(where: { $0.status == .pendingReview }) {
            let submission = Self.makeSubmissionSummary(latestSubmissions[pending.id])
            let supporting = makeStudentReviewSupportingText(milestone: pending, submission: submission)
            return (pending, submission, "Needs review", .review, supporting, .moodle, 0)
        }

        if let revision = milestones.first(where: { $0.status == .changesRequested }) {
            let submission = Self.makeSubmissionSummary(latestSubmissions[revision.id])
            let supporting = makeProgressSupportingText(
                milestone: revision,
                approvedCount: approvedCount,
                applicableCount: applicableCount
            )
            return (revision, submission, "Revision", .revision, supporting, .progress, 1)
        }

        if let overdue = milestones.first(where: {
            ($0.status == .inProgress || $0.status == .upcoming) && ($0.dueAt ?? .distantFuture) < now
        }) {
            let submission = Self.makeSubmissionSummary(latestSubmissions[overdue.id])
            let supporting = makeProgressSupportingText(
                milestone: overdue,
                approvedCount: approvedCount,
                applicableCount: applicableCount
            )
            return (overdue, submission, "Missed update", .attention, supporting, .progress, 2)
        }

        if let inProgress = milestones.first(where: { $0.status == .inProgress }) {
            let submission = Self.makeSubmissionSummary(latestSubmissions[inProgress.id])
            let supporting = makeProgressSupportingText(
                milestone: inProgress,
                approvedCount: approvedCount,
                applicableCount: applicableCount
            )
            return (inProgress, submission, inProgress.status.workspaceTitle, .active, supporting, .progress, 3)
        }

        if let upcoming = milestones.first(where: { $0.status == .upcoming }) {
            let submission = Self.makeSubmissionSummary(latestSubmissions[upcoming.id])
            let supporting = makeProgressSupportingText(
                milestone: upcoming,
                approvedCount: approvedCount,
                applicableCount: applicableCount
            )
            return (upcoming, submission, upcoming.status.workspaceTitle, .neutral, supporting, .progress, 4)
        }

        if projectStatus == .completed {
            let latestApproved = milestones.last(where: { $0.status == .approved })
            let submission = latestApproved.flatMap { Self.makeSubmissionSummary(latestSubmissions[$0.id]) }
            return (latestApproved, submission, "Completed", .approved, "Placement complete", .progress, 6)
        }

        if let approved = milestones.last(where: { $0.status == .approved }) {
            let submission = Self.makeSubmissionSummary(latestSubmissions[approved.id])
            let supporting = "\(approvedCount) of \(applicableCount) approved"
            return (approved, submission, approved.status.workspaceTitle, .approved, supporting, .progress, 5)
        }

        if let exempt = milestones.first(where: { $0.status == .notApplicable }) {
            return (exempt, nil, exempt.status.workspaceTitle, .neutral, "No applicable stages", .progress, 6)
        }

        return (nil, nil, "No milestones", .neutral, "No milestones assigned yet", .progress, 7)
    }

    private func makeStudentReviewSupportingText(
        milestone: Milestone,
        submission: ProgressSubmissionSummary?
    ) -> String {
        if let submission {
            let fileTotal = submission.evidenceFiles.count + submission.imageCount
            if fileTotal > 0 {
                return fileTotal == 1 ? "1 evidence file" : "\(fileTotal) evidence files"
            }
            return "Submitted \(submission.submittedAt.formatted(.dateTime.day().month(.abbreviated)))"
        }
        if let dueAt = milestone.dueAt {
            return "Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))"
        }
        return milestone.stage.workspaceName
    }

    private func makeProgressSupportingText(
        milestone: Milestone,
        approvedCount: Int,
        applicableCount: Int
    ) -> String {
        if let dueAt = milestone.dueAt {
            return "Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))"
        }
        if applicableCount > 0 {
            return "\(approvedCount) of \(applicableCount) approved"
        }
        return milestone.stage.workspaceTitle
    }

    private func makeDetailsText(
        milestone: Milestone,
        submission: ProgressSubmissionSummary?
    ) -> String {
        var parts: [String] = []
        if let submission {
            let fileTotal = submission.evidenceFiles.count + submission.imageCount
            if fileTotal > 0 {
                parts.append(fileTotal == 1 ? "1 evidence file" : "\(fileTotal) evidence files")
            }
            parts.append(submission.submittedAt.formatted(.dateTime.day().month(.abbreviated)))
        }
        if let dueAt = milestone.dueAt, milestone.status == .changesRequested || parts.isEmpty {
            parts.append("Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))")
        }
        if parts.isEmpty {
            parts.append(milestone.stage.workspaceName)
        }
        return parts.joined(separator: " · ")
    }

    static func makeSubmissionSummary(_ submission: ProgressSubmission?) -> ProgressSubmissionSummary? {
        guard let submission, let submittedAt = submission.submittedAt else { return nil }
        return ProgressSubmissionSummary(
            id: submission.id,
            fieldResponses: submission.fieldResponses,
            version: submission.version,
            completedWork: submission.completedWork,
            nextAction: submission.nextAction,
            individualContribution: submission.individualContribution,
            evidenceFiles: submission.evidence.map {
                EvidenceFileSummary(
                    id: $0.id,
                    fileName: $0.fileName,
                    byteCount: $0.byteCount,
                    contentType: $0.contentType,
                    uploadedAt: $0.uploadedAt
                )
            },
            imageCount: submission.images.count,
            skillCluster: submission.skillCluster,
            skillReflection: submission.skillReflection?.trimmingCharacters(in: .whitespacesAndNewlines),
            submittedAt: submittedAt,
            previousSubmissionID: submission.previousSubmissionID
        )
    }

    private static func validHTTPSURL(_ url: URL?) -> URL? {
        guard let url, url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}

// MARK: - Shared Supervision UI Helpers

struct SupervisionStatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, UfuqTheme.compactSpacing)
            .padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
    }
}

#if DEBUG
extension SupervisionSnapshot {
    static var previewSample: SupervisionSnapshot {
        let calendar = Calendar(identifier: .gregorian)
        let checkpointDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22))
        let submittedDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 18))
        let checkInDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 23, hour: 10, minute: 0))
        let reflection2Date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 15))
        let reflection1Date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 9))
        let proposalDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 5))

        let noorRevision1 = ProgressSubmissionSummary(
            id: "preview-sub-noor-v1",
            version: 1,
            completedWork: "Initial wireframes and stakeholder notes drafted for Campus Companion.",
            nextAction: "Build interactive prototype screens and document user feedback.",
            individualContribution: "Created screen flows and summarized campus navigation interviews.",
            evidenceFiles: [
                EvidenceFileSummary(
                    id: "ev-noor-0",
                    fileName: "Wireframe notes.pdf",
                    byteCount: 640_000,
                    contentType: "application/pdf",
                    uploadedAt: reflection2Date
                )
            ],
            imageCount: 1,
            skillCluster: .communication,
            skillReflection: "Summarized stakeholder requirements clearly for the project team.",
            submittedAt: reflection2Date ?? Date(),
            previousSubmissionID: nil
        )

        let noorSubmission = ProgressSubmissionSummary(
            id: "preview-sub-noor-v2",
            version: 2,
            completedWork: "Completed interface prototype screens for campus navigation.",
            nextAction: "Add test evidence and update individual contribution.",
            individualContribution: "Designed navigation screens and conducted initial walkthrough.",
            evidenceFiles: [
                EvidenceFileSummary(
                    id: "ev-noor-1",
                    fileName: "Interface prototype.pdf",
                    byteCount: 1_200_000,
                    contentType: "application/pdf",
                    uploadedAt: submittedDate
                )
            ],
            imageCount: 2,
            skillCluster: .problemSolving,
            skillReflection: "Resolved wayfinding layout conflicts after testing with two peers.",
            submittedAt: submittedDate ?? Date(),
            previousSubmissionID: noorRevision1.id
        )

        let noorFeedback = [
            SubmissionReviewSummary(
                id: "preview-rev-noor-1",
                submissionID: noorSubmission.id,
                decision: .changesRequested,
                feedback: "Test evidence and contribution update needed",
                requestedChanges: ["Attach test evidence", "Clarify individual contribution"],
                verifiedSkills: [.problemSolving, .communication],
                createdAt: submittedDate ?? Date()
            ),
            SubmissionReviewSummary(
                id: "preview-rev-noor-0",
                submissionID: noorRevision1.id,
                decision: .changesRequested,
                feedback: "Good wireframe direction. Expand the interactive screens for revision 2.",
                requestedChanges: ["Add interactive prototype PDF"],
                verifiedSkills: [.communication],
                createdAt: reflection2Date ?? Date()
            )
        ]
        _ = checkInDate

        let approvedPreview = [
            ApprovedMilestoneSummary(id: "app-2", title: "Biweekly reflection 2", stageName: "First Contact", approvedAt: reflection2Date, dueAt: reflection2Date),
            ApprovedMilestoneSummary(id: "app-1", title: "Biweekly reflection 1", stageName: "Orbit", approvedAt: reflection1Date, dueAt: reflection1Date),
            ApprovedMilestoneSummary(id: "app-0", title: "Project proposal", stageName: "Launch", approvedAt: proposalDate, dueAt: proposalDate)
        ]

        let items = [
            SupervisorQueueItem(
                id: "preview-1",
                studentID: "preview-ali",
                studentLabel: "Ali Hassan",
                projectID: "proj-1",
                projectTitle: "Smart wayfinding",
                milestoneTitle: "Project Plan milestone",
                stageName: "CLP checkpoint",
                statusLabel: "Needs review",
                statusTone: .review,
                detailsText: "2 evidence files · 18 Oct",
                category: .review,
                kind: .needsReview,
                dueAt: checkpointDate,
                submittedAt: submittedDate,
                instructions: "Submit the updated project plan and supporting evidence.",
                moodleURL: nil,
                submission: nil,
                approvedMilestones: Array(approvedPreview.suffix(2)),
                approvedMilestonesCount: 2,
                applicableMilestonesCount: 7
            ),
            SupervisorQueueItem(
                id: "preview-2",
                studentID: "preview-maryam",
                studentLabel: "Maryam Isa",
                projectID: "proj-2",
                projectTitle: "Inclusive campus",
                milestoneTitle: "First Contact evidence",
                stageName: "CLP checkpoint",
                statusLabel: "Needs review",
                statusTone: .review,
                detailsText: "1 evidence file · 18 Oct",
                category: .review,
                kind: .needsReview,
                dueAt: checkpointDate,
                submittedAt: submittedDate,
                instructions: "Upload first contact notes and reflection.",
                moodleURL: nil,
                submission: nil,
                approvedMilestones: Array(approvedPreview.suffix(2)),
                approvedMilestonesCount: 2,
                applicableMilestonesCount: 7
            ),
            SupervisorQueueItem(
                id: "preview-3",
                studentID: "preview-noor",
                studentLabel: "Noor Ahmed",
                projectID: "proj-3",
                projectTitle: "Campus Companion",
                milestoneTitle: "Biweekly reflection 3",
                stageName: "CLP checkpoint",
                statusLabel: "Revision",
                statusTone: .revision,
                detailsText: "Check-in · Due 22 Oct",
                category: .followUp,
                kind: .revision,
                dueAt: checkpointDate,
                submittedAt: submittedDate,
                instructions: "Awaiting text evidence and an individual contribution update.",
                moodleURL: nil,
                submission: nil,
                approvedMilestones: approvedPreview,
                approvedMilestonesCount: 3,
                applicableMilestonesCount: 7
            ),
            SupervisorQueueItem(
                id: "preview-4",
                studentID: "preview-omar",
                studentLabel: "Omar Khalid",
                projectID: "proj-4",
                projectTitle: "Community portal",
                milestoneTitle: "Checkpoint overdue",
                stageName: "First Contact",
                statusLabel: "At risk",
                statusTone: .attention,
                detailsText: "Follow up on the missing progress update",
                category: .followUp,
                kind: .overdue,
                dueAt: checkpointDate,
                submittedAt: nil,
                instructions: "Submit initial placement milestone evidence.",
                moodleURL: nil,
                submission: nil,
                approvedMilestones: [approvedPreview[2]],
                approvedMilestonesCount: 1,
                applicableMilestonesCount: 7
            )
        ]

        let assignedStudents = [
            AssignedStudentRecord(
                id: "proj-1#preview-ali",
                studentID: "preview-ali",
                studentLabel: "Ali Hassan",
                projectID: "proj-1",
                projectTitle: "Smart wayfinding",
                statusLabel: "Needs review",
                statusTone: .review,
                supportingText: "2 evidence files",
                actionKind: .moodle,
                currentMilestoneTitle: "Project Plan milestone",
                currentStageName: "Launch",
                currentInstructions: "Submit the updated project plan and supporting evidence.",
                currentDueAt: checkpointDate,
                moodleURL: nil,
                latestSubmission: nil,
                approvedMilestones: Array(approvedPreview.suffix(2)),
                approvedMilestonesCount: 2,
                applicableMilestonesCount: 7,
                priorityRank: 0
            ),
            AssignedStudentRecord(
                id: "proj-2#preview-maryam",
                studentID: "preview-maryam",
                studentLabel: "Maryam Isa",
                projectID: "proj-2",
                projectTitle: "Inclusive campus",
                statusLabel: "Needs review",
                statusTone: .review,
                supportingText: "1 evidence file",
                actionKind: .moodle,
                currentMilestoneTitle: "First Contact evidence",
                currentStageName: "First Contact",
                currentInstructions: "Upload first contact notes and reflection.",
                currentDueAt: checkpointDate,
                moodleURL: nil,
                latestSubmission: nil,
                approvedMilestones: Array(approvedPreview.suffix(2)),
                approvedMilestonesCount: 2,
                applicableMilestonesCount: 7,
                priorityRank: 0
            ),
            AssignedStudentRecord(
                id: "proj-3#preview-noor",
                studentID: "preview-noor",
                studentLabel: "Noor Ahmed",
                projectID: "proj-3",
                projectTitle: "Campus Companion",
                statusLabel: "Revision",
                statusTone: .revision,
                supportingText: "Due 22 Oct",
                actionKind: .progress,
                currentMilestoneID: "preview-ms-noor-3",
                currentMilestoneStatus: .changesRequested,
                currentMilestoneTitle: "Biweekly reflection 3",
                currentStageName: "Checkpoint",
                currentInstructions: "Awaiting test evidence and an individual contribution update.",
                currentDueAt: checkpointDate,
                moodleURL: nil,
                latestSubmission: noorSubmission,
                revisions: [noorSubmission, noorRevision1],
                previousSubmissionsCount: 1,
                approvedMilestones: approvedPreview,
                approvedMilestonesCount: 3,
                applicableMilestonesCount: 7,
                priorityRank: 1,
                previewFeedback: noorFeedback
            ),
            AssignedStudentRecord(
                id: "proj-4#preview-omar",
                studentID: "preview-omar",
                studentLabel: "Omar Khalid",
                projectID: "proj-4",
                projectTitle: "Community portal",
                statusLabel: "In progress",
                statusTone: .active,
                supportingText: "Due 22 Oct",
                actionKind: .progress,
                currentMilestoneTitle: "Biweekly reflection 2",
                currentStageName: "First Contact",
                currentInstructions: "Submit initial placement milestone evidence.",
                currentDueAt: checkpointDate,
                moodleURL: nil,
                latestSubmission: nil,
                approvedMilestones: [approvedPreview[2]],
                approvedMilestonesCount: 1,
                applicableMilestonesCount: 7,
                priorityRank: 3
            )
        ]

        return SupervisionSnapshot(
            assignedStudentCount: 12,
            pendingReviewCount: 4,
            followUpCount: 2,
            totalMilestonesCount: 12,
            nextCheckpointDate: checkpointDate,
            queueItems: items,
            assignedStudents: assignedStudents
        )
    }
}

extension SupervisorMoodleItem {
    /// Preview item representing an eligible latest submitted revision (`v2`) with `pendingReview` status and an older revision (`v1`).
    static var previewPendingReview: SupervisorMoodleItem {
        let baseStudent = SupervisionSnapshot.previewSample.assignedStudents[2]
        let groupedPreviewFeedback = Dictionary(grouping: baseStudent.previewFeedback, by: \.submissionID)
        return SupervisorMoodleItem(
            projectID: baseStudent.projectID,
            milestoneID: baseStudent.currentMilestoneID,
            milestoneStatus: .pendingReview,
            studentLabel: baseStudent.studentLabel,
            projectTitle: baseStudent.projectTitle,
            stageName: baseStudent.currentStageName,
            milestoneTitle: baseStudent.currentMilestoneTitle,
            statusLabel: "Needs review",
            statusTone: .review,
            statusHeadline: "Pending supervisor review",
            detailsText: baseStudent.supportingText,
            dueAt: baseStudent.currentDueAt,
            moodleURL: baseStudent.moodleURL,
            submission: baseStudent.latestSubmission,
            revisions: baseStudent.revisions,
            previewFeedbackBySubmissionID: groupedPreviewFeedback
        )
    }
}
#endif


// Observe only individual name records while a supervisor screen is visible.
// The initial snapshot still supplies the roster and all progress data.
struct SupervisorNameUpdates: ViewModifier {
    @Binding var snapshot: SupervisionSnapshot?
    let enabled: Bool

    func body(content: Content) -> some View {
        let students = enabled ? snapshot?.assignedStudents ?? [] : []
        return content.task(id: students.map(\.id)) {
            guard !students.isEmpty else { return }
            let (updates, continuation) = AsyncStream<(String, String)>.makeStream()
            let listeners = students.map { student in
                let key = student.id
                return Firestore.firestore().collection("projects").document(student.projectID)
                    .collection("studentDisplay").document(student.studentID)
                    .addSnapshotListener { document, error in
                        guard error != nil || document?.metadata.isFromCache == false else { return }
                        let name = (document?.get("displayName") as? String)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        continuation.yield((key, name.isEmpty ? "Assigned student" : name))
                    }
            }
            defer {
                listeners.forEach { $0.remove() }
                continuation.finish()
            }
            for await (key, name) in updates {
                guard !Task.isCancelled, var current = snapshot,
                      let index = current.assignedStudents.firstIndex(where: { $0.id == key }),
                      current.assignedStudents[index].studentLabel != name else { continue }
                current.assignedStudents[index].studentLabel = name
                let title = current.assignedStudents[index].projectTitle
                if !current.assignedStudents.contains(where: {
                    $0.projectTitle == title && $0.studentLabel == "Assigned student"
                }) {
                    let warning = SupervisorDataLoader.missingNameWarning(projectTitle: title)
                    current.warnings.removeAll { $0 == warning }
                }
                for i in current.queueItems.indices {
                    let item = current.queueItems[i]
                    if "\(item.projectID)#\(item.studentID)" == key {
                        current.queueItems[i].studentLabel = name
                    }
                }
                snapshot = current
            }
        }
    }
}
