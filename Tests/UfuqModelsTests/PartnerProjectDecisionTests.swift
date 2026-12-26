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
