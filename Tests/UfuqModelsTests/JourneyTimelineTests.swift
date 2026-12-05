import Foundation
import Testing
import UfuqModels

private func stage(_ stage: JourneyStage, _ status: MilestoneStatus, due: Date? = nil) -> Milestone {
    Milestone(id: stage.rawValue, projectID: "project", studentID: "student", stage: stage,
              instructions: "", requiredEvidence: [], dueAt: due, moodleURL: nil,
              reviewerID: "reviewer", status: status, exemptionReason: nil, approvedAt: nil)
}

@Test func timelineUsesStageOrderInsteadOfDeadlines() {
    let timeline = JourneyTimeline(milestones: [
        stage(.landing, .upcoming, due: .distantPast), stage(.orbit, .upcoming), stage(.launch, .approved)
    ])
    #expect(timeline.milestones.map(\.stage) == [.launch, .orbit, .landing])
    #expect(timeline.current?.stage == .orbit)
}

@Test func currentStageUsesLiveWorkAndSkipsApprovedAndExemptStages() {
    for status in [MilestoneStatus.inProgress, .pendingReview, .changesRequested] {
        let timeline = JourneyTimeline(milestones: [
            stage(.launch, .approved), stage(.orbit, .notApplicable),
            stage(.firstContact, .upcoming), stage(.checkpoint, status)
        ])
        #expect(timeline.current?.stage == .checkpoint)
        #expect(timeline.applicableCount == 3)
        #expect(timeline.approvedCount == 1)
        #expect(timeline.progress == 1.0 / 3.0)
    }
}

@Test func finishedEmptyAndExemptJourneysDoNotInventACurrentStage() {
    let complete = JourneyTimeline(milestones: [stage(.launch, .approved), stage(.orbit, .notApplicable)])
    #expect(complete.current == nil)
    #expect(complete.progress == 1)
    for milestones in [[], [stage(.launch, .notApplicable)]] {
        let timeline = JourneyTimeline(milestones: milestones)
        #expect(timeline.current == nil)
        #expect(timeline.progress == nil)
        #expect(timeline.applicableCount == 0)
    }
}
