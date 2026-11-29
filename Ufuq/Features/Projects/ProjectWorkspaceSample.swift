import Foundation
import UfuqModels

/// Read-only prototype records. Never use these as a signed-in user's project data.
/// Acceptance, membership creation and approvals belong to trusted backend actions.
enum ProjectWorkspaceSample {
    static let studentID = "demo-workspace-student"
    private static let start = Date(timeIntervalSince1970: 1_794_787_200)

    static let project = Project(
        id: "demo-campus-companion", opportunityID: "demo-mobile",
        title: "Campus companion", studentIDs: [studentID],
        supervisorIDs: ["demo-supervisor"], industryPartnerIDs: ["demo-publisher"],
        coordinatorIDs: ["demo-coordinator"], cohortID: "demo-cohort",
        journeyTemplateID: "demo-journey-v1", status: .active,
        createdAt: start, completedAt: nil
    )

    static let membership = ProjectMembership(
        id: "demo-accepted-application", projectID: project.id,
        applicationID: "demo-accepted-application", studentID: studentID,
        joinedAt: start
    )

    static let milestones: [Milestone] = JourneyStage.allCases.enumerated().map { index, stage in
        Milestone(
            id: "demo-campus-\(stage.rawValue)", projectID: project.id,
            studentID: studentID, stage: stage,
            instructions: stage == .checkpoint
                ? "Review your progress with your assigned supervisor and identify the next action."
                : "Follow the requirements supplied by your assigned journey template.",
            requiredEvidence: [],
            dueAt: start.addingTimeInterval(Double(index + 1) * 14 * 86_400),
            moodleURL: nil, reviewerID: "demo-supervisor",
            status: index < 3 ? .approved : (stage == .checkpoint ? .inProgress : .upcoming),
            exemptionReason: nil, approvedAt: index < 3 ? start : nil
        )
    }
}
