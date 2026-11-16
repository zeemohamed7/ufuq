import Foundation
import Testing
import UfuqModels

@Test func progressRequiresApprovalAndExcludesExemptions() throws {
    func milestone(_ status: MilestoneStatus) -> Milestone {
        Milestone(id: UUID().uuidString, projectID: "project", studentID: "student",
                  stage: .launch, instructions: "", requiredEvidence: [], dueAt: nil,
                  moodleURL: nil, reviewerID: "supervisor", status: status,
                  exemptionReason: status == .notApplicable ? "Exempt" : nil, approvedAt: nil)
    }
    let milestones = [milestone(.approved), milestone(.pendingReview), milestone(.notApplicable)]
    #expect(JourneyProgress.fraction(for: milestones) == 0.5)
    #expect(JourneyProgress.fraction(for: [milestone(.pendingReview)]) == 0)
    #expect(JourneyProgress.fraction(for: [milestone(.notApplicable)]) == nil)
    #expect(JourneyProgress.fraction(for: []) == nil)
    let data = try JSONEncoder().encode(milestones)
    let decoded = try JSONDecoder().decode([Milestone].self, from: data)
    #expect(decoded.map(\.status) == milestones.map(\.status))
}
