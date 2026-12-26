//
//  SupervisorDashboardService.swift
//  Ufuq
//
//  Created by Widad Mohamed on 03/12/2026.
//

import FirebaseFirestore
import Foundation
import SwiftUI
import UfuqModels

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
            currentMilestoneTitle: milestoneTitle,
            currentStageName: stageName,
            currentInstructions: instructions,
            currentDueAt: dueAt,
            moodleURL: moodleURL,
            latestSubmission: submission,
            approvedMilestones: approvedMilestones,
            approvedMilestonesCount: approvedMilestonesCount,
            applicableMilestonesCount: applicableMilestonesCount,
            priorityRank: kind == .needsReview ? 0 : (kind == .revision ? 1 : 2),
            currentMilestoneID: id
        )
    }
}

struct ApprovedMilestoneSummary: Identifiable, Hashable {
    let id: String
    let title: String
    let stageName: String
    let approvedAt: Date?
    let dueAt: Date?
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
    let statusLabel: String
    let statusTone: SupervisionTone
    let supportingText: String
    let actionKind: ActionKind
    let currentMilestoneTitle: String
    let currentStageName: String
    let currentInstructions: String
    let currentDueAt: Date?
    let moodleURL: URL?
    let latestSubmission: ProgressSubmissionSummary?
    let approvedMilestones: [ApprovedMilestoneSummary]
    let approvedMilestonesCount: Int
    let applicableMilestonesCount: Int
    let priorityRank: Int
    var currentMilestoneID: String? = nil
}

struct ProgressSubmissionSummary: Hashable {
    var fieldResponses: [StageFieldResponse]? = nil
    let version: Int
    let completedWork: String
    let nextAction: String
    let individualContribution: String
    let evidenceFiles: [EvidenceFileSummary]
    let imageCount: Int
    let submittedAt: Date
}

struct EvidenceFileSummary: Identifiable, Hashable {
    let id: String
    let fileName: String
    let byteCount: Int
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
}

// MARK: - Shared Moodle Detail Payload

struct SupervisorMoodleItem: Hashable {
    let studentLabel: String
    let projectTitle: String
    let stageName: String
    let milestoneTitle: String
    let statusHeadline: String
    let detailsText: String
    let moodleURL: URL?
    let submission: ProgressSubmissionSummary?

    init(queueItem: SupervisorQueueItem) {
        self.studentLabel = queueItem.studentLabel
        self.projectTitle = queueItem.projectTitle
        self.stageName = queueItem.stageName
        self.milestoneTitle = queueItem.milestoneTitle
        self.statusHeadline = queueItem.moodleURL != nil
            ? "Submitted on Moodle"
            : (queueItem.kind == .needsReview ? "Pending supervisor review" : "Revision requested")
        self.detailsText = queueItem.detailsText
        self.moodleURL = queueItem.moodleURL
        self.submission = queueItem.submission
    }

    init(student: AssignedStudentRecord) {
        self.studentLabel = student.studentLabel
        self.projectTitle = student.projectTitle
        self.stageName = student.currentStageName
        self.milestoneTitle = student.currentMilestoneTitle
        self.statusHeadline = student.actionKind == .moodle
            ? "Pending supervisor review"
            : student.statusLabel
        self.detailsText = student.supportingText
        self.moodleURL = student.moodleURL
        self.submission = student.latestSubmission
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

    private func snapshot(from data: SupervisorDataSnapshot) -> SupervisionSnapshot {
        var latest: [String: ProgressSubmission] = [:]
        for submission in data.submissions {
            if submission.version > (latest[submission.milestoneID]?.version ?? -1) {
                latest[submission.milestoneID] = submission
            }
        }
        var result = buildSnapshot(
            assignedStudentCount: Set(data.projects.flatMap(\.studentIDs)).count,
            projects: data.projects,
            projectsByID: Dictionary(uniqueKeysWithValues: data.projects.map { ($0.id, $0) }),
            milestones: data.milestones, latestSubmissions: latest,
            names: data.names, loadingProjects: data.loadingProjectIDs,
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
        milestones.filter { milestone in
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
                statusLabel = "Overdue"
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
                applicableMilestonesCount: applicable.count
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
            latestSubmissions: latestSubmissions, names: names,
            loadingProjects: loadingProjects, unavailableProjects: unavailableProjects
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
                    approvedCount: approved.count,
                    applicableCount: applicable.count,
                    now: now,
                    latestSubmissions: latestSubmissions
                )

                records.append(
                    AssignedStudentRecord(
                        id: key,
                        studentID: studentID,
                        studentLabel: names[key] ?? "Assigned student",
                        projectID: project.id,
                        projectTitle: project.title,
                        statusLabel: loadingProjects.contains(project.id) ? "Loading progress" : unavailableProjects.contains(project.id) ? "Progress unavailable" : focus.statusLabel,
                        statusTone: unavailableProjects.contains(project.id) ? .attention : focus.tone,
                        supportingText: loadingProjects.contains(project.id) ? "Loading milestone details…" : unavailableProjects.contains(project.id) ? "Your student assignment is available. Pull to refresh to retry progress." : focus.supportingText,
                        actionKind: focus.actionKind,
                        currentMilestoneTitle: focus.milestone?.stage.workspaceTitle ?? (loadingProjects.contains(project.id) ? "Loading progress" : unavailableProjects.contains(project.id) ? "Progress unavailable" : "No milestones assigned"),
                        currentStageName: focus.milestone?.stage.workspaceName ?? "Project",
                        currentInstructions: focus.milestone?.instructions ?? "",
                        currentDueAt: focus.milestone?.dueAt,
                        moodleURL: Self.validHTTPSURL(focus.milestone?.moodleURL),
                        latestSubmission: focus.submission,
                        approvedMilestones: approvedSummaries,
                        approvedMilestonesCount: approved.count,
                        applicableMilestonesCount: applicable.count,
                        priorityRank: focus.priorityRank,
                        currentMilestoneID: focus.milestone?.id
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
            return (overdue, submission, "Overdue", .attention, supporting, .progress, 2)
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

        if let approved = milestones.first(where: { $0.status == .approved }) {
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
        if milestone.moodleURL != nil {
            return "Moodle record"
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
        if milestone.moodleURL != nil {
            parts.append("Moodle record")
        }
        if let dueAt = milestone.dueAt, milestone.status == .changesRequested || parts.isEmpty {
            parts.append("Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))")
        }
        if parts.isEmpty {
            parts.append(milestone.stage.workspaceName)
        }
        return parts.joined(separator: " · ")
    }

    private static func makeSubmissionSummary(_ submission: ProgressSubmission?) -> ProgressSubmissionSummary? {
        guard let submission, let submittedAt = submission.submittedAt else { return nil }
        return ProgressSubmissionSummary(
            fieldResponses: submission.fieldResponses,
            version: submission.version,
            completedWork: submission.completedWork,
            nextAction: submission.nextAction,
            individualContribution: submission.individualContribution,
            evidenceFiles: submission.evidence.map {
                EvidenceFileSummary(id: $0.id, fileName: $0.fileName, byteCount: $0.byteCount)
            },
            imageCount: submission.images.count,
            submittedAt: submittedAt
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
        let reflection2Date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 15))
        let reflection1Date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 9))
        let proposalDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 5))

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
                detailsText: "2 evidence files · Moodle record · 18 Oct",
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
                detailsText: "1 evidence file · Moodle record · 18 Oct",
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
                currentMilestoneTitle: "Biweekly reflection 3",
                currentStageName: "Checkpoint",
                currentInstructions: "Awaiting text evidence and an individual contribution update.",
                currentDueAt: checkpointDate,
                moodleURL: nil,
                latestSubmission: nil,
                approvedMilestones: approvedPreview,
                approvedMilestonesCount: 3,
                applicableMilestonesCount: 7,
                priorityRank: 1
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
