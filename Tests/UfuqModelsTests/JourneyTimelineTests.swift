import Foundation
import Testing
import UfuqModels

private func stage(_ stage: JourneyStage, _ status: MilestoneStatus, due: Date? = nil) -> Milestone {
    var result = Milestone(id: stage.rawValue, projectID: "project", studentID: "student", stage: stage,
              instructions: "", requiredEvidence: [], dueAt: due, moodleURL: nil,
              reviewerID: "reviewer", status: status, exemptionReason: nil, approvedAt: nil)
    result.currentSubmissionID = stage.rawValue + "-v1"
    return result
}

func testReceipt(_ milestone: Milestone, launch: Milestone) -> PartnerProjectDecision {
    let id = milestone.currentSubmissionID!
    return PartnerProjectDecision(id: id, submissionID: id, milestoneID: milestone.id,
        projectID: milestone.projectID, studentID: milestone.studentID, partnerID: "partner",
        partnerName: "Partner", kind: milestone.stage == .launch ? .proposalApproval : .finalSignOff,
        feedback: "", proposalMilestoneID: launch.id, createdAt: Date())
}

private var approvedLaunchReceipt: PartnerProjectDecision {
    let launch = stage(.launch, .approved)
    return testReceipt(launch, launch: launch)
}

@Test func timelineUsesStageOrderInsteadOfDeadlines() {
    let timeline = JourneyTimeline(milestones: [
        stage(.landing, .upcoming, due: .distantPast), stage(.orbit, .upcoming), stage(.launch, .approved)
    ], partnerDecisions: [approvedLaunchReceipt])
    #expect(timeline.milestones.map(\.stage) == [.launch, .orbit, .landing])
    #expect(timeline.current?.stage == .orbit)
}

@Test func currentStageUsesLiveWorkAndSkipsApprovedAndExemptStages() {
    for status in [MilestoneStatus.inProgress, .pendingReview, .changesRequested] {
        let timeline = JourneyTimeline(milestones: [
            stage(.launch, .approved), stage(.orbit, .notApplicable),
            stage(.firstContact, .upcoming), stage(.checkpoint, status)
        ], partnerDecisions: [approvedLaunchReceipt])
        #expect(timeline.current?.stage == .checkpoint)
        #expect(timeline.applicableCount == 3)
        #expect(timeline.approvedCount == 1)
        #expect(timeline.progress == 1.0 / 3.0)
    }
}

@Test func finishedEmptyAndExemptJourneysDoNotInventACurrentStage() {
    let complete = JourneyTimeline(milestones: [stage(.launch, .approved), stage(.orbit, .notApplicable)], partnerDecisions: [approvedLaunchReceipt])
    #expect(complete.current == nil)
    #expect(complete.progress == 1)
    for milestones in [[], [stage(.launch, .notApplicable)]] {
        let timeline = JourneyTimeline(milestones: milestones)
        #expect(timeline.current == nil)
        #expect(timeline.progress == nil)
        #expect(timeline.applicableCount == 0)
    }
}

private func template(_ stages: [JourneyStage]) -> JourneyTemplate {
    JourneyTemplate(id: "p_v1", cohortID: "p", version: 1, stages: stages.map {
        JourneyStageDefinition(stage: $0, instructions: "", requiredEvidence: [],
                               daysAfterStart: 0, reviewerRole: .supervisor)
    }, publishedAt: Date())
}

@Test(arguments: [1, 3, 7, 8, 9, 21])
func timelineUsesTemplateLengthAndRepeatsOnlyArtwork(count: Int) {
    let defaults = JourneyStage.defaults
    let ids = (0..<count).map { i in
        i < defaults.count ? defaults[i] : JourneyStage(rawValue: "custom-\(i)")
    }
    let records = ids.reversed().map { stage($0, $0 == ids.last ? .inProgress : .approved) }
    let timeline = JourneyTimeline(milestones: records, template: template(ids), partnerDecisions: [approvedLaunchReceipt])
    let images = ["JourneyLaunch", "JourneyOrbit", "JourneyFirstContact", "JourneyCheckpoint",
                  "JourneyAlignment", "JourneyFinalOrbit", "JourneyLanding"]
    #expect(timeline.nodes.map(\.stage) == ids)
    #expect(timeline.nodes.map(\.planetAsset) == (0..<count).map { images[$0 % images.count] })
    #expect(timeline.current?.stage == ids.last)
    #expect(timeline.approvedCount == count - 1)
    #expect(timeline.applicableCount == count)
}

@Test func orderedCustomStagesKeepIdentityAndTitlesWhenRenamed() throws {
    let custom = JourneyStage(rawValue: "custom-abc")
    var version = template([.landing, custom, .launch])
    version.stages[1].title = "Research presentation"
    let encoded = try JSONEncoder().encode(version)
    let decoded = try JSONDecoder().decode(JourneyTemplate.self, from: encoded)
    let timeline = JourneyTimeline(milestones: [
        stage(.orbit, .approved), stage(.launch, .notApplicable),
        stage(custom, .changesRequested), stage(.landing, .approved)
    ], template: decoded)
    #expect(timeline.nodes.map(\.planetAsset) == ["JourneyLanding", "JourneyOrbit", "JourneyLaunch"])
    #expect(timeline.title(for: custom) == "Research presentation")
    #expect(timeline.current?.id == "custom-abc")
    #expect(timeline.progress == 0.5)
    #expect(timeline.milestones.map(\.stage) == [.landing, custom, .launch])
    #expect(try JSONEncoder().encode(JourneyStage.launch) == Data("\"launch\"".utf8))
    #expect(try JSONDecoder().decode(JourneyStage.self, from: Data("\"new-stage\"".utf8)).rawValue == "new-stage")
}

@Test func missingAssignmentsDoNotInventMilestonesOrShowCompletion() {
    let timeline = JourneyTimeline(milestones: [stage(.launch, .approved)], template: template([.launch, .orbit]))
    #expect(timeline.nodes.count == 2)
    #expect(timeline.nodes.last?.milestone == nil)
    let assigned = JourneyTimeline(milestones: [stage(.launch, .approved), stage(.orbit, .upcoming)],
                                   template: template([.launch, .orbit]))
    #expect(assigned.nodes.map(\.id) == timeline.nodes.map(\.id))
    #expect(timeline.current?.stage == .launch)
    #expect(timeline.hasUnassignedStages)
    #expect(timeline.progress == 0.5)
    let exempt = JourneyTimeline(milestones: [stage(.launch, .notApplicable)], template: template([.launch]))
    #expect(exempt.progress == nil)
}

@Test func projectKeepsItsPublishedVersion() {
    let project = Project(id: "project", opportunityID: "o", title: "Test", studentIDs: [], supervisorIDs: [],
                          industryPartnerIDs: [], coordinatorIDs: [], cohortID: "p", journeyTemplateID: "p_v1",
                          status: .active, createdAt: Date(), completedAt: nil)
    let original = template([.orbit, .launch])
    #expect(original.isPublishedVersion(for: project))
    var newer = original
    newer.id = "p_v2"
    newer.version = 2
    #expect(!newer.isPublishedVersion(for: project))
    var invalid = original
    invalid.cohortID = "other"
    #expect(!invalid.isPublishedVersion(for: project))
    #expect(!template([.launch, .launch]).isPublishedVersion(for: project))
}

@Test func completionRequiresEveryApplicableStageOnThePublishedTemplate() {
    let published = template([.launch, .orbit])
    let approved = stage(.launch, .approved)
    #expect(!JourneyTimeline(milestones: [approved, stage(.orbit, .notApplicable)], template: published).isComplete)
    let final = stage(.landing, .approved)
    let plan = template([.launch, .orbit, .landing])
    let receipts = [approvedLaunchReceipt, testReceipt(final, launch: approved)]
    let records = [approved, stage(.orbit, .notApplicable), final]
    #expect(JourneyTimeline(milestones: records, template: plan, partnerDecisions: receipts).isComplete)
    let awaitingPartner = JourneyTimeline(milestones: records, template: plan, partnerDecisions: [approvedLaunchReceipt])
    #expect(awaitingPartner.isAcademicallyComplete)
    #expect(!awaitingPartner.isComplete)
    #expect(!JourneyTimeline(milestones: records, template: plan, partnerDecisions: [receipts[1]]).isComplete)
    var changed = final
    changed.currentSubmissionID = "revised"
    #expect(!JourneyTimeline(milestones: [approved, records[1], changed], template: plan, partnerDecisions: receipts).isComplete)
    #expect(!JourneyTimeline(milestones: [approved, stage(.orbit, .inProgress), final], template: plan, partnerDecisions: receipts).isComplete)
    #expect(!JourneyTimeline(milestones: [approved, stage(.orbit, .pendingReview)], template: published).isComplete)
    #expect(!JourneyTimeline(milestones: [approved], template: published).isComplete)
    #expect(!JourneyTimeline(milestones: [approved]).isComplete)
    #expect(!JourneyTimeline(milestones: [stage(.launch, .notApplicable)], template: template([.launch])).isComplete)
}

@Test func pinnedDeadlineUsesCalendarDaysAndOnlyActionableWork() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 43200)
    func days(_ offset: Int, _ status: MilestoneStatus = .inProgress) -> Int? {
        let due = calendar.date(byAdding: .day, value: offset, to: now)?.addingTimeInterval(3600)
        return JourneyTimeline(milestones: [stage(.launch, status, due: due)])
            .urgentCheckpoint(at: now, calendar: calendar)?.days
    }
    #expect(days(-2) == -2)
    #expect(days(0) == 0)
    #expect(days(3) == 3)
    #expect(days(4) == nil)
    for status in [MilestoneStatus.approved, .notApplicable, .pendingReview] {
        #expect(days(-1, status) == nil)
    }
    #expect(JourneyTimeline(milestones: [stage(.launch, .inProgress)]).urgentCheckpoint(at: now) == nil)
}

@Test func studentHomePrioritizesRevisionAndExcludesSubmittedWork() {
    let now = Date()
    func action(_ status: MilestoneStatus, days: Int) -> JourneyTimeline.StudentAction? {
        let due = Calendar.current.date(byAdding: .day, value: days, to: now)
        return JourneyTimeline(milestones: [stage(.launch, status, due: due)]).studentAction(at: now)
    }
    #expect(action(.changesRequested, days: -2) == .revise)
    #expect(action(.pendingReview, days: -2) == nil)
    #expect(action(.approved, days: -2) == nil)
    #expect(action(.inProgress, days: -1) == .overdue)
    #expect(action(.inProgress, days: 3) == .dueSoon)
    #expect(action(.inProgress, days: 4) == nil)
}

private func awardProject() -> Project {
    Project(id: "project", opportunityID: "listing", title: "Placement",
            studentIDs: ["student", "peer"], supervisorIDs: ["supervisor"],
            industryPartnerIDs: ["partner"], coordinatorIDs: [], cohortID: "p",
            journeyTemplateID: "p_v1", status: .active, createdAt: .distantPast, completedAt: nil)
}

@Test func horizonAwardsUseIndividualApprovalsAndRespectMissingStages() {
    let project = awardProject()
    var thesis = stage(.finalOrbit, .approved)
    thesis.approvedAt = Date(timeIntervalSince1970: 100)
    let plan = template([.finalOrbit, .landing])
    func kinds(_ milestones: [Milestone], uid: String = "student") -> Set<AchievementKind> {
        let timeline = JourneyTimeline(milestones: milestones, template: plan)
        return Set(HorizonAward.earned(studentID: uid, issued: [], journeys: [(project, timeline)]).map(\.kind))
    }
    #expect(kinds([stage(.finalOrbit, .pendingReview)]).isEmpty)
    #expect(kinds([thesis]) == [.researchContributor, .teamCollaborator])
    #expect(kinds([thesis], uid: "peer").isEmpty)
    #expect(kinds([thesis, stage(.landing, .notApplicable)]) == [.researchContributor, .teamCollaborator])
    #expect(kinds([stage(.finalOrbit, .notApplicable), stage(.landing, .notApplicable)]).isEmpty)
}

@Test func horizonAwardsKeepEarliestEvidenceAndIgnoreCancelledProjects() {
    var project = awardProject()
    project.studentIDs = ["student"]
    project.industryPartnerIDs = []
    project.status = .completed
    project.completedAt = Date(timeIntervalSince1970: 200)
    let timeline = JourneyTimeline(milestones: [stage(.launch, .approved)], templateUnavailable: true)
    let issued = EarnedAchievement(id: "prior", studentID: "student", kind: .firstProjectCompleted,
                                   projectID: "prior", supportingReviewIDs: [], awardedAt: .distantPast)
    let awards = HorizonAward.earned(studentID: "student", issued: [issued], journeys: [(project, timeline)])
    #expect(awards.map(\.projectID) == ["prior"])
    #expect(HorizonAward.earned(studentID: "student", issued: [], journeys: [(project, timeline)]).isEmpty)
    project.status = .cancelled
    #expect(HorizonAward.earned(studentID: "student", issued: [], journeys: [(project, timeline)]).isEmpty)
}

@Test func overdueReflectionRequiresTheStudentsOwnProposalApproval() {
    let launch = stage(.launch, .approved)
    let records = [launch, stage(.orbit, .approved), stage(.firstContact, .inProgress, due: .distantPast)]
    var other = launch
    other.studentID = "another-student"
    let blocked = JourneyTimeline(milestones: records, partnerDecisions: [testReceipt(other, launch: other)])
    #expect(blocked.current?.isSubmissionOverdue(at: Date()) == false)
    let active = JourneyTimeline(milestones: records, partnerDecisions: [approvedLaunchReceipt])
    #expect(active.current?.stage == .firstContact)
    #expect(active.current?.isSubmissionOverdue(at: Date()) == true)
}

@Test func partnerOnlyApprovalWaitHasNoStudentDeadline() {
    let now = Date()
    let launch = stage(.launch, .approved, due: .distantPast)
    let proposalWait = JourneyTimeline(milestones: [launch])
    #expect(proposalWait.pendingPartnerDecision == .proposalApproval)
    #expect(!proposalWait.currentNeedsStudentSubmission)
    #expect(proposalWait.urgentCheckpoint(at: now) == nil)
    #expect(proposalWait.studentAction(at: now) == nil)

    let landing = stage(.landing, .approved, due: .distantPast)
    let finalWait = JourneyTimeline(milestones: [launch, landing], partnerDecisions: [testReceipt(launch, launch: launch)])
    #expect(finalWait.pendingPartnerDecision == .finalSignOff)
    #expect(!finalWait.currentNeedsStudentSubmission)
    #expect(finalWait.studentAction(at: now) == nil)

    let revision = JourneyTimeline(milestones: [stage(.launch, .changesRequested, due: .distantPast)])
    #expect(revision.pendingPartnerDecision == nil)
    #expect(revision.currentNeedsStudentSubmission)
    #expect(revision.studentAction(at: now) == .revise)
}
