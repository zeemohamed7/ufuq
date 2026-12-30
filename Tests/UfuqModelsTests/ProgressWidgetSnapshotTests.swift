import Foundation
import Testing
import UfuqModels

private func makeProject(id: String = "proj-1", title: String = "Campus Companion") -> Project {
    Project(
        id: id,
        opportunityID: "opp-1",
        title: title,
        studentIDs: ["student-1"],
        supervisorIDs: ["sup-1"],
        industryPartnerIDs: ["partner-1"],
        coordinatorIDs: ["coord-1"],
        cohortID: "cohort-1",
        journeyTemplateID: "tpl-1",
        status: .active,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        completedAt: nil
    )
}

private func makeMilestone(_ stage: JourneyStage, _ status: MilestoneStatus, version: Int? = nil) -> Milestone {
    Milestone(
        id: "m-\(stage.rawValue)",
        projectID: "proj-1",
        studentID: "student-1",
        stage: stage,
        instructions: "",
        requiredEvidence: [],
        dueAt: nil,
        moodleURL: nil,
        reviewerID: "sup-1",
        status: status,
        exemptionReason: status == .notApplicable ? "Exempt" : nil,
        approvedAt: status == .approved ? Date() : nil,
        currentVersion: version
    )
}

@Test func activeSnapshotMatchesFigmaCheckpointProgressAndQuickUpdate() {
    let timeline = JourneyTimeline(milestones: [
        makeMilestone(.launch, .approved),
        makeMilestone(.orbit, .approved),
        makeMilestone(.firstContact, .approved),
        makeMilestone(.checkpoint, .inProgress),
        makeMilestone(.alignment, .upcoming),
        makeMilestone(.finalOrbit, .upcoming),
        makeMilestone(.landing, .upcoming)
    ])

    let snapshot = ProgressWidgetSnapshot.active(project: makeProject(), timeline: timeline)
    #expect(snapshot.status == .active)
    #expect(snapshot.projectTitle == "Campus Companion")
    #expect(snapshot.approvedCount == 3)
    #expect(snapshot.totalCount == 7)
    #expect(snapshot.fractionText == "3 / 7")
    #expect(abs(snapshot.progressFraction - (3.0 / 7.0)) < 0.0001)
    #expect(snapshot.currentMilestoneID == "m-checkpoint")
    #expect(snapshot.smallFooterText == "Next: Checkpoint")
    #expect(snapshot.mediumSubtitleText == "Checkpoint · Next progress update")
    #expect(snapshot.canAddUpdate)
}

@Test func activeSnapshotReflectsPendingReviewAndLockedPrerequisites() {
    let pendingTimeline = JourneyTimeline(milestones: [
        makeMilestone(.launch, .pendingReview),
        makeMilestone(.orbit, .upcoming)
    ])
    let pendingSnapshot = ProgressWidgetSnapshot.active(project: makeProject(), timeline: pendingTimeline)
    #expect(!pendingSnapshot.canAddUpdate)
    #expect(pendingSnapshot.smallFooterText == "In review: Launch")
    #expect(pendingSnapshot.mediumSubtitleText == "Launch · Awaiting supervisor review")
    #expect(pendingSnapshot.addUpdateURL == pendingSnapshot.viewProgressURL)

    let lockedTimeline = JourneyTimeline(milestones: [
        makeMilestone(.firstContact, .upcoming)
    ])
    let lockedSnapshot = ProgressWidgetSnapshot.active(project: makeProject(), timeline: lockedTimeline)
    #expect(lockedSnapshot.currentMilestoneID == "m-firstContact")
    #expect(!lockedSnapshot.canAddUpdate)
    #expect(lockedSnapshot.mediumSubtitleText == "First Contact · Waiting on prior submission")
}

@Test func activeSnapshotHandlesCompletedAndEmptyProjects() {
    let completeTimeline = JourneyTimeline(milestones: [
        makeMilestone(.launch, .approved),
        makeMilestone(.orbit, .notApplicable),
        makeMilestone(.landing, .approved)
    ])
    let complete = ProgressWidgetSnapshot.active(project: makeProject(), timeline: completeTimeline)
    #expect(complete.fractionText == "2 / 2")
    #expect(complete.progressFraction == 1.0)
    #expect(complete.smallFooterText == "All stages approved")
    #expect(!complete.canAddUpdate)

    let empty = ProgressWidgetSnapshot.active(project: makeProject(), timeline: JourneyTimeline(milestones: []))
    #expect(empty.fractionText == "0 / 0")
    #expect(empty.progressFraction == 0.0)
    #expect(empty.smallFooterText == "Awaiting milestones")
    #expect(!empty.canAddUpdate)
}

@Test func widgetRouteRoundTripsCustomURLs() {
    let updateRoute = WidgetRoute(action: .addUpdate, projectID: "proj-1", milestoneID: "m-checkpoint")
    let parsedUpdate = WidgetRoute(url: updateRoute.url)
    #expect(parsedUpdate == updateRoute)

    let progressRoute = WidgetRoute(action: .viewProgress, projectID: "proj-1")
    let parsedProgress = WidgetRoute(url: progressRoute.url)
    #expect(parsedProgress == progressRoute)

    #expect(WidgetRoute(url: URL(string: "https://example.com/progress")!) == nil)
    #expect(WidgetRoute(url: URL(string: "ufuq://unknown")!) == nil)
}

@Test func progressWidgetStorePersistsAndDefaultsCleanly() throws {
    let suite = "test.ufuq.widget.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    #expect(ProgressWidgetStore.load(from: defaults).status == .signedOut)

    let saved = ProgressWidgetSnapshot.preview
    ProgressWidgetStore.save(saved, to: defaults)
    let loaded = ProgressWidgetStore.load(from: defaults)
    #expect(loaded == saved)

    ProgressWidgetStore.save(.noActiveProject(), to: defaults)
    #expect(ProgressWidgetStore.load(from: defaults).status == .noActiveProject)
}

@Test func submissionOrderRequiresWorkButDoesNotWaitForReview() {
    let empty = JourneyTimeline(milestones: [])
    #expect(empty.canSubmit(makeMilestone(.launch, .upcoming)))
    #expect(empty.canSubmit(makeMilestone(.orbit, .upcoming)))
    for (prior, stage) in zip(JourneyStage.defaults.dropFirst(), JourneyStage.defaults.dropFirst(2)) {
        let target = makeMilestone(stage, .upcoming)
        #expect(!empty.canSubmit(target))
        for status in [MilestoneStatus.inProgress, .upcoming, .pendingReview, .approved, .changesRequested, .notApplicable] {
            let timeline = JourneyTimeline(milestones: [makeMilestone(prior, status), target])
            #expect(timeline.canSubmit(target) == (status != .inProgress && status != .upcoming))
            #expect(!timeline.canSubmit(makeMilestone(stage, .pendingReview)))
        }
    }
}
