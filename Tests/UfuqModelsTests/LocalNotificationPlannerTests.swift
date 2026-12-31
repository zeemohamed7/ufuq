import Foundation
import Testing
@testable import UfuqModels

@Test func deadlineRemindersScheduleOnlyActionableStudentMilestonesWithinActiveProjects() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let activeProject = sampleProject(id: "proj-1", status: .active, studentIDs: ["s1", "s2"])
    let completedProject = sampleProject(id: "proj-2", status: .completed, studentIDs: ["s1"])

    let actionable = sampleMilestone(id: "m1", projectID: "proj-1", studentID: "s1", stage: .launch,
                                     dueAt: now.addingTimeInterval(100_000), status: .inProgress)
    let changesNeeded = sampleMilestone(id: "m2", projectID: "proj-1", studentID: "s1", stage: .orbit,
                                        dueAt: now.addingTimeInterval(1_800), status: .changesRequested)
    let submitted = sampleMilestone(id: "m3", projectID: "proj-1", studentID: "s1", stage: .firstContact,
                                    dueAt: now.addingTimeInterval(100_000), status: .pendingReview)
    let approved = sampleMilestone(id: "m4", projectID: "proj-1", studentID: "s1", stage: .checkpoint,
                                   dueAt: now.addingTimeInterval(100_000), status: .approved)
    let exempt = sampleMilestone(id: "m5", projectID: "proj-1", studentID: "s1", stage: .alignment,
                                 dueAt: now.addingTimeInterval(100_000), status: .notApplicable)
    let teammateMilestone = sampleMilestone(id: "m6", projectID: "proj-1", studentID: "s2", stage: .landing,
                                            dueAt: now.addingTimeInterval(100_000), status: .upcoming)
    let inactiveMilestone = sampleMilestone(id: "m7", projectID: "proj-2", studentID: "s1", stage: .launch,
                                            dueAt: now.addingTimeInterval(100_000), status: .upcoming)

    let template = JourneyTemplate(
        id: "tmpl-1",
        cohortID: "cohort-1",
        version: 1,
        stages: [
            JourneyStageDefinition(stage: .launch, instructions: "", requiredEvidence: [], daysAfterStart: 0, reviewerRole: .supervisor, title: "Proposal PDF"),
            JourneyStageDefinition(stage: .orbit, instructions: "", requiredEvidence: [], daysAfterStart: 14, reviewerRole: .supervisor, title: "Biweekly Reflection 1"),
            JourneyStageDefinition(stage: .firstContact, instructions: "", requiredEvidence: [], daysAfterStart: 28, reviewerRole: .supervisor),
            JourneyStageDefinition(stage: .checkpoint, instructions: "", requiredEvidence: [], daysAfterStart: 42, reviewerRole: .supervisor),
            JourneyStageDefinition(stage: .alignment, instructions: "", requiredEvidence: [], daysAfterStart: 56, reviewerRole: .supervisor)
        ],
        publishedAt: now.addingTimeInterval(-86_400)
    )

    let timeline1 = JourneyTimeline(
        milestones: [actionable, changesNeeded, submitted, approved, exempt, teammateMilestone],
        template: template
    )
    let timeline2 = JourneyTimeline(milestones: [inactiveMilestone])

    let planned = LocalNotificationPlanner.deadlineReminders(
        uid: "s1",
        role: .student,
        projects: [activeProject, completedProject],
        timelinesByProjectID: ["proj-1": timeline1, "proj-2": timeline2],
        enabled: true,
        now: now
    )

    #expect(Set(planned.map(\.id)) == [
        "ufuq.reminder.milestone.proj-1.m1.24h",
        "ufuq.reminder.milestone.proj-1.m1.1h",
        "ufuq.reminder.milestone.proj-1.m2.soon"
    ])
    #expect(planned.first(where: { $0.id.hasSuffix("m1.24h") })?.title == "Due tomorrow: Proposal PDF")
    #expect(planned.first(where: { $0.id.hasSuffix("m2.soon") })?.title == "Due soon: Biweekly Reflection 1")

    let disabled = LocalNotificationPlanner.deadlineReminders(
        uid: "s1",
        role: .student,
        projects: [activeProject],
        timelinesByProjectID: ["proj-1": timeline1],
        enabled: false,
        now: now
    )
    #expect(disabled.isEmpty)

    let supervisor = LocalNotificationPlanner.deadlineReminders(
        uid: "sup-1",
        role: .supervisor,
        projects: [activeProject],
        timelinesByProjectID: ["proj-1": timeline1],
        enabled: true,
        now: now
    )
    #expect(supervisor.isEmpty)
}

@Test func meetingRemindersIncludeOnlyConfirmedFutureMeetingsInActiveProjects() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let active = sampleProject(id: "p1", status: .active, studentIDs: ["s1"], supervisorIDs: ["sup1"])
    let inactive = sampleProject(id: "p2", status: .cancelled, studentIDs: ["s1"], supervisorIDs: ["sup1"])

    let confirmedReq = MeetingRequest(
        id: "r1", projectID: "p1", studentID: "s1", supervisorID: "sup1",
        startsAt: now.addingTimeInterval(3_600), mode: .campus, agenda: "Sprint Check-In",
        createdAt: now, status: .accepted, reply: nil, updatedAt: nil,
        scheduledBySupervisor: false, teamsLink: nil, rescheduleStartsAt: nil,
        rescheduleProposedBy: nil, rescheduleResponses: nil, reschedulePendingCount: nil
    )
    let shortNoticeReq = MeetingRequest(
        id: "r2", projectID: "p1", studentID: "s1", supervisorID: "sup1",
        startsAt: now.addingTimeInterval(300), mode: .teams, agenda: "Quick Sync",
        createdAt: now, status: .accepted, reply: nil, updatedAt: nil,
        scheduledBySupervisor: true, teamsLink: nil, rescheduleStartsAt: nil,
        rescheduleProposedBy: nil, rescheduleResponses: nil, reschedulePendingCount: nil
    )
    let pendingReq = MeetingRequest(
        id: "r3", projectID: "p1", studentID: "s1", supervisorID: "sup1",
        startsAt: now.addingTimeInterval(3_600), mode: .campus, agenda: "Pending",
        createdAt: now, status: .pending, reply: nil, updatedAt: nil,
        scheduledBySupervisor: false, teamsLink: nil, rescheduleStartsAt: nil,
        rescheduleProposedBy: nil, rescheduleResponses: nil, reschedulePendingCount: nil
    )
    let cancelledProjectReq = MeetingRequest(
        id: "r4", projectID: "p2", studentID: "s1", supervisorID: "sup1",
        startsAt: now.addingTimeInterval(3_600), mode: .campus, agenda: "Inactive Project",
        createdAt: now, status: .accepted, reply: nil, updatedAt: nil,
        scheduledBySupervisor: false, teamsLink: nil, rescheduleStartsAt: nil,
        rescheduleProposedBy: nil, rescheduleResponses: nil, reschedulePendingCount: nil
    )

    let confirmedTeam = ProjectMeeting(
        id: "tm1", projectID: "p1", organizerID: "sup1", coordinatorOrganized: false,
        participantIDs: ["s1", "sup1"], responses: ["s1": .accepted, "sup1": .accepted],
        startsAt: now.addingTimeInterval(7_200), mode: .teams, agenda: "Group Review",
        createdAt: now, cancelled: false, teamsLink: nil, updatedAt: nil,
        rescheduleStartsAt: nil, rescheduleProposedBy: nil,
        rescheduleResponses: nil, reschedulePendingCount: nil
    )
    let waitingTeam = ProjectMeeting(
        id: "tm2", projectID: "p1", organizerID: "sup1", coordinatorOrganized: false,
        participantIDs: ["s1", "sup1"], responses: ["s1": .pending, "sup1": .accepted],
        startsAt: now.addingTimeInterval(7_200), mode: .teams, agenda: "Awaiting Reply",
        createdAt: now, cancelled: false, teamsLink: nil, updatedAt: nil,
        rescheduleStartsAt: nil, rescheduleProposedBy: nil,
        rescheduleResponses: nil, reschedulePendingCount: nil
    )
    let declinedTeam = ProjectMeeting(
        id: "tm3", projectID: "p1", organizerID: "sup1", coordinatorOrganized: false,
        participantIDs: ["s1", "sup1"], responses: ["s1": .declined, "sup1": .accepted],
        startsAt: now.addingTimeInterval(7_200), mode: .teams, agenda: "Declined",
        createdAt: now, cancelled: false, teamsLink: nil, updatedAt: nil,
        rescheduleStartsAt: nil, rescheduleProposedBy: nil,
        rescheduleResponses: nil, reschedulePendingCount: nil
    )

    let planned = LocalNotificationPlanner.meetingReminders(
        uid: "s1",
        role: .student,
        projects: [active, inactive],
        meetingRequests: [confirmedReq, shortNoticeReq, pendingReq, cancelledProjectReq],
        teamMeetings: [confirmedTeam, waitingTeam, declinedTeam],
        enabled: true,
        now: now
    )

    #expect(planned.map(\.id) == [
        "ufuq.reminder.meetingReq.r1.15m",
        "ufuq.reminder.meetingReq.r2.soon",
        "ufuq.reminder.teamMeeting.tm1.15m"
    ])
    #expect(planned[1].fireDate == now.addingTimeInterval(240))
    #expect(planned[2].title == "Team meeting in 15 minutes")

    #expect(LocalNotificationPlanner.meetingReminders(
        uid: "s1",
        role: .student,
        projects: [active],
        meetingRequests: [confirmedReq],
        teamMeetings: [confirmedTeam],
        enabled: false,
        now: now
    ).isEmpty)
}

@Test func plannedRemindersSortChronologicallyAndRespectLimit() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let project = sampleProject(id: "p1", status: .active, studentIDs: ["s1"], supervisorIDs: ["sup1"])
    let requests = (1...5).map { index in
        MeetingRequest(
            id: "r\(index)", projectID: "p1", studentID: "s1", supervisorID: "sup1",
            startsAt: now.addingTimeInterval(TimeInterval((6 - index) * 3_600)),
            mode: .campus, agenda: "Meeting \(index)", createdAt: now, status: .accepted,
            reply: nil, updatedAt: nil, scheduledBySupervisor: false, teamsLink: nil,
            rescheduleStartsAt: nil, rescheduleProposedBy: nil,
            rescheduleResponses: nil, reschedulePendingCount: nil
        )
    }

    let capped = LocalNotificationPlanner.plannedReminders(
        uid: "s1",
        role: .student,
        projects: [project],
        timelinesByProjectID: [:],
        meetingRequests: requests,
        teamMeetings: [],
        preferences: LocalNotificationPreferences(clpDeadlines: true, meetings: true, partnerRegistrations: true),
        now: now,
        limit: 2
    )

    #expect(capped.count == 2)
    #expect(capped.map(\.id) == [
        "ufuq.reminder.meetingReq.r5.15m",
        "ufuq.reminder.meetingReq.r4.15m"
    ])
}

@Test func foregroundBannerTrackerSeedsInitialUnreadAndEmitsOnlyNewAllowedAlerts() {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    var tracker = ForegroundBannerTracker()

    let existing = sampleNotification(id: "n1", destination: .application, createdAt: base)
    let readOld = sampleNotification(id: "n2", destination: .application, createdAt: base, readAt: base)

    let firstBatch = tracker.consume(notifications: [existing, readOld]) { _ in true }
    #expect(firstBatch.isEmpty)

    let arrivedAllowed = sampleNotification(id: "n3", destination: .meeting, createdAt: base.addingTimeInterval(30))
    let arrivedSuppressed = sampleNotification(id: "n4", destination: .milestone, createdAt: base.addingTimeInterval(40))
    let arrivedRead = sampleNotification(id: "n5", destination: .application, createdAt: base.addingTimeInterval(50), readAt: base)

    let secondBatch = tracker.consume(notifications: [existing, arrivedAllowed, arrivedSuppressed, arrivedRead]) { item in
        item.destination != .milestone
    }
    #expect(secondBatch.count == 1)
    #expect(secondBatch[0].id == "ufuq.live.notif.n3")
    #expect(secondBatch[0].userInfo == [
        "route": "alerts",
        "destination": "meeting",
        "recordID": "rec-n3"
    ])

    // Re-observing the same notifications must not emit duplicates.
    let thirdBatch = tracker.consume(notifications: [existing, arrivedAllowed, arrivedSuppressed]) { _ in true }
    #expect(thirdBatch.isEmpty)

    let reg1 = sampleRegistration(id: "reg-1", updatedAt: base)
    #expect(tracker.consumePartnerRegistrations([reg1], enabled: true).isEmpty)

    let reg2 = sampleRegistration(id: "reg-2", updatedAt: base.addingTimeInterval(60), emailVerifiedAt: base)
    let waiting = sampleRegistration(id: "reg-2", updatedAt: base.addingTimeInterval(30))
    #expect(!waiting.isReadyForReview)
    #expect(tracker.consumePartnerRegistrations([waiting], enabled: true).isEmpty)
    #expect(reg2.isReadyForReview)
    let regBanners = tracker.consumePartnerRegistrations([reg1, reg2], enabled: true)
    #expect(regBanners.count == 1)
    #expect(regBanners[0].id == "ufuq.live.partnerReg.reg-2")
    #expect(regBanners[0].body == "Ali · Email verified — ready for review")

    let badge = ForegroundBannerTracker.badgeCount(
        unreadNotifications: [existing, arrivedAllowed, arrivedSuppressed],
        unseenPendingRegistrations: 2,
        chatAlertCount: 1,
        role: .coordinator,
        partnerRegistrationsEnabled: true
    ) { $0.destination != .milestone }
    #expect(badge == 5)
}

private func sampleProject(
    id: String,
    status: ProjectStatus,
    studentIDs: [String] = [],
    supervisorIDs: [String] = []
) -> Project {
    Project(
        id: id,
        opportunityID: "opp-1",
        title: "AI Capstone",
        studentIDs: studentIDs,
        supervisorIDs: supervisorIDs,
        industryPartnerIDs: [],
        coordinatorIDs: ["coord-1"],
        cohortID: "cohort-1",
        journeyTemplateID: "tmpl-1",
        status: status,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        completedAt: nil
    )
}

private func sampleMilestone(
    id: String,
    projectID: String,
    studentID: String,
    stage: JourneyStage,
    dueAt: Date?,
    status: MilestoneStatus
) -> Milestone {
    Milestone(
        id: id,
        projectID: projectID,
        studentID: studentID,
        stage: stage,
        instructions: "Submit deliverable",
        requiredEvidence: [],
        dueAt: dueAt,
        moodleURL: nil,
        reviewerID: "sup-1",
        status: status,
        exemptionReason: nil,
        approvedAt: nil
    )
}

private func sampleNotification(
    id: String,
    destination: NotificationDestination,
    createdAt: Date,
    readAt: Date? = nil
) -> AppNotification {
    AppNotification(
        id: id,
        recipientID: "u1",
        title: "Update \(id)",
        message: "Body \(id)",
        destination: destination,
        recordID: "rec-\(id)",
        createdAt: createdAt,
        readAt: readAt
    )
}

private func sampleRegistration(
    id: String,
    updatedAt: Date,
    emailVerifiedAt: Date? = nil
) -> IndustryPartnerRegistration {
    IndustryPartnerRegistration(
        id: id,
        contactName: "Ali",
        email: "ali@example.com",
        organizationName: "Batelco",
        jobTitle: "Lead",
        phone: "12345678",
        website: "https://example.com",
        organizationDescription: "Partner",
        status: .pending,
        createdAt: updatedAt,
        updatedAt: updatedAt,
        emailVerifiedAt: emailVerifiedAt
    )
}
