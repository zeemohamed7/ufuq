import Foundation

public enum PartnerDecisionKind: String, Codable, Sendable {
    case proposalApproval, finalSignOff

    /// Dashboard visibility only; backend rules still authorize every decision.
    public func requiresAction(projectStatus: ProjectStatus, milestoneStatus: MilestoneStatus,
                               hasSubmission: Bool, hasDecision: Bool,
                               proposalApproved: Bool) -> Bool {
        guard hasSubmission, !hasDecision, projectStatus != .cancelled else { return false }
        switch self {
        case .proposalApproval:
            return projectStatus == .active &&
                [.pendingReview, .changesRequested, .approved].contains(milestoneStatus)
        case .finalSignOff:
            return milestoneStatus == .approved && proposalApproved
        }
    }
}

/// A partner's immutable acknowledgement of one student's submitted revision.
/// This never grants academic credit or changes milestone approval.
public struct PartnerProjectDecision: Codable, Identifiable, Sendable {
    public let id: String
    public let submissionID: String
    public let milestoneID: String
    public let projectID: String
    public let studentID: String
    public let partnerID: String
    public let partnerName: String
    public let kind: PartnerDecisionKind
    public let feedback: String
    public let proposalMilestoneID: String
    public let createdAt: Date

    public init(id: String, submissionID: String, milestoneID: String, projectID: String,
                studentID: String, partnerID: String, partnerName: String, kind: PartnerDecisionKind,
                feedback: String, proposalMilestoneID: String, createdAt: Date) {
        self.id = id; self.submissionID = submissionID; self.milestoneID = milestoneID
        self.projectID = projectID; self.studentID = studentID; self.partnerID = partnerID
        self.partnerName = partnerName; self.kind = kind; self.feedback = feedback
        self.proposalMilestoneID = proposalMilestoneID; self.createdAt = createdAt
    }
}

/// Distinguishes academic milestone completion from partner final sign-off and final project closure.
public enum PlacementCompletionStatus: Equatable, Sendable {
    case inProgress
    case academicallyCompleteAwaitingSignOff
    case signedOffAwaitingProjectClosure
    case placementComplete

    public static func evaluate(
        academicComplete: Bool,
        hasPartnerFinalSignOff: Bool,
        projectStatus: ProjectStatus
    ) -> PlacementCompletionStatus {
        guard academicComplete else { return .inProgress }
        guard hasPartnerFinalSignOff else { return .academicallyCompleteAwaitingSignOff }
        return projectStatus == .completed ? .placementComplete : .signedOffAwaitingProjectClosure
    }
}
