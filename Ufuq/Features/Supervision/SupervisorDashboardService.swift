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

struct SupervisorQueueItem: Identifiable, Hashable {
    enum Category: String, CaseIterable, Hashable {
        case review = "Review"
        case followUp = "Follow-up"
    }

    let id: String
    let studentID: String
    let studentLabel: String
    let projectTitle: String
    let milestoneTitle: String
    let stageName: String
    let statusLabel: String
    let detailsText: String
    let category: Category
    let dueAt: Date?
    let submittedAt: Date?
    let instructions: String
    let moodleURL: URL?
    let submission: ProgressSubmissionSummary?
    let approvedMilestonesCount: Int
    let applicableMilestonesCount: Int
}

struct ProgressSubmissionSummary: Hashable {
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
    let assignedStudentCount: Int
    let pendingReviewCount: Int
    let followUpCount: Int
    let totalMilestonesCount: Int
    let nextCheckpointDate: Date?
    let queueItems: [SupervisorQueueItem]
}

// MARK: - Firestore Service

@MainActor
final class SupervisorDashboardService {
    private let projectService = FirebaseProjectService()

    func fetchSnapshot(uid: String) async throws -> SupervisionSnapshot {
        let projects = try await projectService.projects(uid: uid, role: .supervisor)
        let assignedStudentCount = Set(projects.flatMap(\.studentIDs)).count

        var allMilestones: [Milestone] = []
        var projectByID: [String: Project] = [:]
        var latestSubmissionByMilestone: [String: ProgressSubmission] = [:]

        for project in projects {
            projectByID[project.id] = project

            async let milestonesTask = projectService.milestones(
                projectID: project.id,
                uid: uid,
                role: .supervisor
            )
            async let submissionsTask = fetchSubmittedRevisions(projectID: project.id)

            let (projectMilestones, projectSubmissions) = try await (milestonesTask, submissionsTask)
            allMilestones.append(contentsOf: projectMilestones)

            for submission in projectSubmissions {
                if let existing = latestSubmissionByMilestone[submission.milestoneID] {
                    if submission.version > existing.version {
                        latestSubmissionByMilestone[submission.milestoneID] = submission
                    }
                } else {
                    latestSubmissionByMilestone[submission.milestoneID] = submission
                }
            }
        }

        return buildSnapshot(
            assignedStudentCount: assignedStudentCount,
            projectsByID: projectByID,
            milestones: allMilestones,
            latestSubmissions: latestSubmissionByMilestone
        )
    }

    private func fetchSubmittedRevisions(projectID: String) async throws -> [ProgressSubmission] {
        let result = try await Firestore.firestore()
            .collection("progressSubmissions")
            .whereField("projectID", isEqualTo: projectID)
            .getDocuments(source: .server)

        return try result.documents.compactMap { document in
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

    private func buildSnapshot(
        assignedStudentCount: Int,
        projectsByID: [String: Project],
        milestones: [Milestone],
        latestSubmissions: [String: ProgressSubmission]
    ) -> SupervisionSnapshot {
        let pendingReviewCount = milestones.filter { $0.status == .pendingReview }.count
        let followUpCount = milestones.filter { $0.status == .changesRequested }.count

        let nextCheckpointDate = milestones
            .filter { $0.dueAt != nil && $0.status != .approved && $0.status != .notApplicable }
            .compactMap(\.dueAt)
            .min()

        let milestonesByProjectAndStudent = Dictionary(grouping: milestones) {
            "\($0.projectID)#\($0.studentID)"
        }

        let actionableMilestones = milestones.filter {
            $0.status == .pendingReview || $0.status == .changesRequested
        }

        let queueItems: [SupervisorQueueItem] = actionableMilestones.map { milestone in
            let projectTitle = projectsByID[milestone.projectID]?.title ?? "Assigned project"
            let studentKey = "\(milestone.projectID)#\(milestone.studentID)"
            let studentMilestones = milestonesByProjectAndStudent[studentKey] ?? []
            let applicable = studentMilestones.filter { $0.status != .notApplicable }
            let approved = applicable.filter { $0.status == .approved }

            let submission = latestSubmissions[milestone.id]
            let submissionSummary = submission.flatMap { record -> ProgressSubmissionSummary? in
                guard let submittedAt = record.submittedAt else { return nil }
                return ProgressSubmissionSummary(
                    version: record.version,
                    completedWork: record.completedWork,
                    nextAction: record.nextAction,
                    individualContribution: record.individualContribution,
                    evidenceFiles: record.evidence.map {
                        EvidenceFileSummary(id: $0.id, fileName: $0.fileName, byteCount: $0.byteCount)
                    },
                    imageCount: record.images.count,
                    submittedAt: submittedAt
                )
            }

            let category: SupervisorQueueItem.Category = milestone.status == .pendingReview
                ? .review
                : .followUp

            let statusLabel = milestone.status == .pendingReview ? "Needs review" : "Revision"

            let detailsText = makeDetailsText(
                milestone: milestone,
                submission: submissionSummary
            )

            return SupervisorQueueItem(
                id: milestone.id,
                studentID: milestone.studentID,
                studentLabel: Self.studentIdentifierLabel(for: milestone.studentID),
                projectTitle: projectTitle,
                milestoneTitle: milestone.stage.workspaceTitle,
                stageName: milestone.stage.workspaceName,
                statusLabel: statusLabel,
                detailsText: detailsText,
                category: category,
                dueAt: milestone.dueAt,
                submittedAt: submissionSummary?.submittedAt,
                instructions: milestone.instructions,
                moodleURL: Self.validHTTPSURL(milestone.moodleURL),
                submission: submissionSummary,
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

        return SupervisionSnapshot(
            assignedStudentCount: assignedStudentCount,
            pendingReviewCount: pendingReviewCount,
            followUpCount: followUpCount,
            totalMilestonesCount: milestones.count,
            nextCheckpointDate: nextCheckpointDate,
            queueItems: queueItems
        )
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

    private static func studentIdentifierLabel(for studentID: String) -> String {
        let short = String(studentID.prefix(6))
        return short.isEmpty ? "Assigned student" : "Student · \(short)"
    }

    private static func validHTTPSURL(_ url: URL?) -> URL? {
        guard let url, url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}

// MARK: - Shared Supervision UI Helpers

struct UfuqSupervisionBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            UfuqTheme.background

            RadialGradient(
                colors: [
                    UfuqTheme.accent.opacity(colorScheme == .dark ? 0.20 : 0.24),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 400
            )

            RadialGradient(
                colors: [
                    UfuqTheme.gold.opacity(0.10),
                    .clear
                ],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 300
            )
        }
    }
}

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

        let items = [
            SupervisorQueueItem(
                id: "preview-1",
                studentID: "preview-ali",
                studentLabel: "Ali Hassan",
                projectTitle: "Smart wayfinding",
                milestoneTitle: "Project Plan milestone",
                stageName: "Launch",
                statusLabel: "Needs review",
                detailsText: "2 evidence files",
                category: .review,
                dueAt: checkpointDate,
                submittedAt: submittedDate,
                instructions: "Submit the updated project plan and supporting evidence.",
                moodleURL: nil,
                submission: nil,
                approvedMilestonesCount: 2,
                applicableMilestonesCount: 7
            ),
            SupervisorQueueItem(
                id: "preview-2",
                studentID: "preview-maryam",
                studentLabel: "Maryam Isa",
                projectTitle: "Inclusive campus",
                milestoneTitle: "First Contact evidence",
                stageName: "First Contact",
                statusLabel: "Needs review",
                detailsText: "1 evidence file",
                category: .review,
                dueAt: checkpointDate,
                submittedAt: submittedDate,
                instructions: "Upload first contact notes and reflection.",
                moodleURL: nil,
                submission: nil,
                approvedMilestonesCount: 2,
                applicableMilestonesCount: 7
            ),
            SupervisorQueueItem(
                id: "preview-3",
                studentID: "preview-noor",
                studentLabel: "Noor Ahmed",
                projectTitle: "Campus Companion",
                milestoneTitle: "Biweekly reflection 3",
                stageName: "Checkpoint",
                statusLabel: "Revision",
                detailsText: "Due 22 Oct",
                category: .followUp,
                dueAt: checkpointDate,
                submittedAt: submittedDate,
                instructions: "Awaiting text evidence and an individual contribution update.",
                moodleURL: nil,
                submission: nil,
                approvedMilestonesCount: 3,
                applicableMilestonesCount: 7
            )
        ]

        return SupervisionSnapshot(
            assignedStudentCount: 12,
            pendingReviewCount: 4,
            followUpCount: 2,
            totalMilestonesCount: 12,
            nextCheckpointDate: checkpointDate,
            queueItems: items
        )
    }
}
#endif
