import Foundation
import Testing
import UfuqModels

@Test func submittedCheckpointNeverCountsAsOverdue() {
    let now = Date(timeIntervalSince1970: 1000)
    for status in [MilestoneStatus.upcoming, .inProgress, .pendingReview, .changesRequested, .approved, .notApplicable] {
        var milestone = Milestone(id: "launch", projectID: "project", studentID: "student",
            stage: .launch, instructions: "", requiredEvidence: [], dueAt: now.addingTimeInterval(-1),
            moodleURL: nil, reviewerID: "supervisor", status: status,
            exemptionReason: nil, approvedAt: nil)
        #expect(milestone.isSubmissionOverdue(at: now) == [.upcoming, .inProgress, .changesRequested].contains(status))
        milestone.dueAt = now.addingTimeInterval(1)
        #expect(!milestone.isSubmissionOverdue(at: now))
        milestone.dueAt = nil
        #expect(!milestone.isSubmissionOverdue(at: now))
    }
}
