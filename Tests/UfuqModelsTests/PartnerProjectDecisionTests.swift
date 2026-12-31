import Foundation
import Testing
@testable import UfuqModels

@Test func partnerDecisionPreservesStudentRevisionAndSigner() throws {
    for kind in [PartnerDecisionKind.proposalApproval, .finalSignOff] {
        let receipt = PartnerProjectDecision(id: "revision-2", submissionID: "revision-2",
            milestoneID: "student-a-stage", projectID: "shared-project", studentID: "student-a",
            partnerID: "partner", partnerName: "Partner reviewer", kind: kind,
            feedback: "Reviewed the submitted scope.", proposalMilestoneID: "student-a-launch",
            createdAt: Date(timeIntervalSince1970: 1000))
        let data = try JSONEncoder().encode(receipt)
        let decoded = try JSONDecoder().decode(PartnerProjectDecision.self, from: data)
        #expect(decoded.id == decoded.submissionID)
        #expect(decoded.studentID == "student-a")
        #expect(decoded.milestoneID == "student-a-stage")
        #expect(decoded.partnerID == "partner")
        #expect(decoded.kind == kind)
        #expect(decoded.proposalMilestoneID == "student-a-launch")
        #expect(decoded.createdAt == receipt.createdAt)
    }
}

@Test func unknownPartnerDecisionKindCannotBeInterpretedAsApproval() {
    #expect(PartnerDecisionKind(rawValue: "approved") == nil)
    #expect(PartnerDecisionKind(rawValue: "changesRequested") == nil)
}

@Test func proposalQueueAllowsOutstandingApprovalsAfterAcademicCompletion() {
    func pending(_ project: ProjectStatus = .active, _ status: MilestoneStatus = .pendingReview,
                 submitted: Bool = true, decided: Bool = false) -> Bool {
        PartnerDecisionKind.proposalApproval.requiresAction(projectStatus: project, milestoneStatus: status,
            hasSubmission: submitted, hasDecision: decided, proposalApproved: false)
    }
    #expect(pending())
    #expect(pending(.active, .approved)) // Academic approval does not replace partner approval.
    #expect(pending(.active, .changesRequested))
    #expect(!pending(submitted: false))
    #expect(!pending(decided: true))
    #expect(pending(.completed, .approved))
    #expect(!pending(.completed, .approved, decided: true))
    #expect(!pending(.completed, .approved, submitted: false))
    #expect(!pending(.cancelled))
    for status in [MilestoneStatus.upcoming, .inProgress, .notApplicable] {
        #expect(!pending(.active, status))
    }
}

@Test func finalSignOffQueueWaitsForBothApprovalsAndRemovesRecordedDecisions() {
    func pending(_ project: ProjectStatus = .active, _ status: MilestoneStatus = .approved,
                 proposalApproved: Bool = true, submitted: Bool = true, decided: Bool = false) -> Bool {
        PartnerDecisionKind.finalSignOff.requiresAction(projectStatus: project, milestoneStatus: status,
            hasSubmission: submitted, hasDecision: decided, proposalApproved: proposalApproved)
    }
    #expect(pending())
    #expect(pending(.completed)) // A completed project may still need its partner receipt.
    #expect(!pending(.cancelled))
    #expect(!pending(.completed, proposalApproved: false))
    #expect(!pending(proposalApproved: false))
    #expect(!pending(submitted: false))
    #expect(!pending(decided: true))
    for status in [MilestoneStatus.upcoming, .inProgress, .pendingReview, .changesRequested, .notApplicable] {
        #expect(!pending(.active, status))
    }
}

@Test func placementCompletionDistinguishesAcademicApprovalPartnerSignOffAndProjectClosure() {
    #expect(PlacementCompletionStatus.evaluate(
        academicComplete: false, hasPartnerFinalSignOff: false, projectStatus: .active
    ) == .inProgress)
    #expect(PlacementCompletionStatus.evaluate(
        academicComplete: false, hasPartnerFinalSignOff: true, projectStatus: .completed
    ) == .inProgress)
    #expect(PlacementCompletionStatus.evaluate(
        academicComplete: true, hasPartnerFinalSignOff: false, projectStatus: .active
    ) == .academicallyCompleteAwaitingSignOff)
    #expect(PlacementCompletionStatus.evaluate(
        academicComplete: true, hasPartnerFinalSignOff: false, projectStatus: .completed
    ) == .academicallyCompleteAwaitingSignOff)
    #expect(PlacementCompletionStatus.evaluate(
        academicComplete: true, hasPartnerFinalSignOff: true, projectStatus: .active
    ) == .signedOffAwaitingProjectClosure)
    #expect(PlacementCompletionStatus.evaluate(
        academicComplete: true, hasPartnerFinalSignOff: true, projectStatus: .completed
    ) == .placementComplete)
}
