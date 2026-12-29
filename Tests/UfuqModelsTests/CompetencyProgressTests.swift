import Foundation
import Testing
@testable import UfuqModels

private let refDate = Date(timeIntervalSince1970: 1_750_000_000)

private func makeProject(
    id: String = "proj-1",
    title: String = "Campus Companion",
    status: ProjectStatus = .active
) -> Project {
    Project(
        id: id,
        opportunityID: "opp-1",
        title: title,
        studentIDs: ["s1"],
        supervisorIDs: ["t1"],
        industryPartnerIDs: ["ip1"],
        coordinatorIDs: ["c1"],
        cohortID: "cohort-1",
        journeyTemplateID: "cohort-1_v1",
        status: status,
        createdAt: refDate.addingTimeInterval(-86_400 * 30),
        completedAt: status == .completed ? refDate : nil
    )
}

private func makeMilestone(
    id: String,
    projectID: String = "proj-1",
    stage: JourneyStage,
    status: MilestoneStatus,
    approvedAt: Date? = nil,
    currentVersion: Int? = nil
) -> Milestone {
    Milestone(
        id: id,
        projectID: projectID,
        studentID: "s1",
        stage: stage,
        instructions: "Complete stage",
        requiredEvidence: [],
        dueAt: nil,
        moodleURL: nil,
        reviewerID: "t1",
        status: status,
        exemptionReason: nil,
        approvedAt: approvedAt,
        currentVersion: currentVersion
    )
}

private func makeProfile(
    skills: [SkillCluster] = [],
    goal: SkillCluster? = nil
) -> StudentProfile {
    StudentProfile(
        id: "s1",
        studentNumber: "202301361",
        programme: "BSc ICT",
        cohortID: "cohort-1",
        contactEmail: "s1@example.com",
        introduction: "",
        interests: [],
        skills: skills,
        developmentGoal: goal,
        cv: nil,
        recommendationConsent: true,
        updatedAt: refDate
    )
}

@Test func emptyJourneyShowsZeroVerifiedAndAllEightCompetencies() {
    let snapshot = CompetencyProgressBuilder.build(
        studentID: "s1",
        projects: [],
        timelinesByProjectID: [:],
        submissions: [],
        reviews: [],
        meetingRequests: [],
        teamMeetings: [],
        profile: makeProfile(skills: [.communication, .technology], goal: .teamwork),
        now: refDate
    )

    #expect(snapshot.competencies.count == 8)
    #expect(snapshot.verifiedCompetencyCount == 0)
    #expect(snapshot.totalVerifiedEvidenceCount == 0)
    #expect(snapshot.totalPendingEvidenceCount == 0)
    #expect(snapshot.homeSummaryText == "No validated skills to show yet")

    let communication = snapshot.competencies.first { $0.skill == .communication }!
    #expect(communication.horizonHeadline == "No evidence yet")
    #expect(communication.constellationStatusText == "Next goal")
    #expect(communication.evidenceCountText == "0 evidence items")

    let teamwork = snapshot.competencies.first { $0.skill == .teamwork }!
    #expect(teamwork.isGrowthArea)
}

@Test func onlyExplicitMeetingSkillsCountForAnAttendingStudent() {
    let project = makeProject()
    let launch = makeMilestone(id: "m-launch", stage: .launch, status: .approved, approvedAt: refDate.addingTimeInterval(-7200))
    let firstContact = makeMilestone(id: "m-fc", stage: .firstContact, status: .pendingReview)
    let checkpoint = makeMilestone(id: "m-cp", stage: .checkpoint, status: .inProgress)
    let timeline = JourneyTimeline(milestones: [launch, firstContact, checkpoint])

    let pastMeeting = MeetingRequest(
        id: "meet-1",
        projectID: "proj-1",
        studentID: "s1",
        supervisorID: "t1",
        startsAt: refDate.addingTimeInterval(-3600),
        mode: .campus,
        agenda: "First Contact check-in",
        createdAt: refDate.addingTimeInterval(-86_400),
        status: .accepted,
        reply: nil,
        updatedAt: nil,
        scheduledBySupervisor: false,
        teamsLink: nil,
        rescheduleStartsAt: nil,
        rescheduleProposedBy: nil,
        rescheduleResponses: nil,
        reschedulePendingCount: nil
    )

    let pastTeamMeeting = ProjectMeeting(
        id: "team-1",
        projectID: "proj-1",
        organizerID: "t1",
        coordinatorOrganized: nil,
        participantIDs: ["t1", "s1"],
        responses: ["s1": .accepted],
        startsAt: refDate.addingTimeInterval(-1800),
        mode: .teams,
        agenda: "Sprint sync",
        createdAt: refDate.addingTimeInterval(-86_400),
        cancelled: false,
        teamsLink: nil,
        updatedAt: nil,
        rescheduleStartsAt: nil,
        rescheduleProposedBy: nil,
        rescheduleResponses: nil,
        reschedulePendingCount: nil
    )

    let snapshot = CompetencyProgressBuilder.build(
        studentID: "s1",
        projects: [project],
        timelinesByProjectID: [project.id: timeline],
        submissions: [],
        reviews: [],
        meetingRequests: [pastMeeting],
        teamMeetings: [pastTeamMeeting],
        profile: makeProfile(),
        now: refDate
    )

    #expect(snapshot.allEvidence.isEmpty)
    let one = AttendanceMeeting.individual(pastMeeting)
    let group = AttendanceMeeting.team(pastTeamMeeting)
    #expect(group.canRecord(uid: "t1", role: .supervisor, project: project, at: refDate))
    #expect(!group.canRecord(uid: "s1", role: .student, project: project, at: refDate))
    #expect(!one.canRecord(uid: "t1", role: .supervisor, project: project, at: refDate.addingTimeInterval(-7200)))
    func evidence(_ status: MeetingAttendance.Status, _ skills: [SkillCluster], by uid: String = "t1") -> [SkillEvidenceItem] {
        let record = MeetingAttendance(status: status, recordedBy: uid, recordedAt: refDate, verifiedSkills: skills)
        return CompetencyProgressBuilder.build(
            studentID: "s1", projects: [project], timelinesByProjectID: [project.id: timeline],
            submissions: [], reviews: [], meetingRequests: [pastMeeting], teamMeetings: [pastTeamMeeting],
            attendanceByMeeting: [one.id: record, group.id: record], now: refDate
        ).allEvidence
    }
    #expect(evidence(.attended, []).isEmpty)
    #expect(evidence(.absent, [.communication]).isEmpty)
    #expect(evidence(.attended, [.communication], by: "s1").isEmpty)
    #expect(evidence(.attended, [.communication], by: "ip1").isEmpty)
    let verified = evidence(.attended, [.technology, .learning])
    #expect(verified.count == 4)
    #expect(Set(verified.map(\.skill)) == [.technology, .learning])
    #expect(verified.allSatisfy { $0.status == .verified && $0.source == .meeting })
}

@Test func onlySupervisorSelectionsVerifySubmissionSkillsEvenAfterRevisions() {
    let project = makeProject()
    let launch = makeMilestone(id: "m-launch", stage: .launch, status: .approved, approvedAt: refDate, currentVersion: 2)
    let timeline = JourneyTimeline(milestones: [launch])

    let submission = ProgressSubmission(
        id: "sub-2",
        projectID: "proj-1",
        milestoneID: "m-launch",
        studentID: "s1",
        version: 2,
        previousSubmissionID: "sub-1",
        completedWork: "Refined milestone scope",
        nextAction: "Begin orbit phase",
        individualContribution: "Authored scope matrix",
        evidence: [],
        images: [],
        skillCluster: .planningAndOrganization,
        skillReflection: "Planned deliverables after feedback",
        submittedAt: refDate.addingTimeInterval(-600),
        createdAt: refDate.addingTimeInterval(-600)
    )

    let review = SubmissionReview(
        id: "sub-2",
        submissionID: "sub-2",
        reviewerID: "t1",
        decision: .approved,
        feedback: "Clear milestones.",
        requestedChanges: [],
        verifiedSkills: [.planningAndOrganization, .technology],
        createdAt: refDate
    )

    let snapshot = CompetencyProgressBuilder.build(
        studentID: "s1",
        projects: [project],
        timelinesByProjectID: [project.id: timeline],
        submissions: [submission],
        reviews: [review],
        meetingRequests: [],
        teamMeetings: [],
        now: refDate
    )

    let planning = snapshot.competencies.first { $0.skill == .planningAndOrganization }!
    #expect(planning.verifiedCount == 1)

    let technology = snapshot.competencies.first { $0.skill == .technology }!
    #expect(technology.verifiedCount == 1)

    let initiative = snapshot.competencies.first { $0.skill == .initiativeAndEnterprise }!
    #expect(initiative.verifiedCount == 0)
    #expect(snapshot.totalVerifiedEvidenceCount == 2)
    #expect(snapshot.allEvidence.allSatisfy { $0.source == .review })

    func evidence(for decision: ReviewDecision, skills: [SkillCluster]) -> [SkillEvidenceItem] {
        var updated = review
        updated.decision = decision
        updated.verifiedSkills = skills
        return CompetencyProgressBuilder.build(
            studentID: "s1", projects: [project], timelinesByProjectID: [project.id: timeline],
            submissions: [submission], reviews: [updated], meetingRequests: [], teamMeetings: [], now: refDate
        ).allEvidence
    }
    #expect(evidence(for: .approved, skills: []).isEmpty)
    #expect(evidence(for: .changesRequested, skills: [.technology]).isEmpty)
    #expect(evidence(for: .approved, skills: [.teamwork, .teamwork]).map(\.skill) == [.teamwork])
}
