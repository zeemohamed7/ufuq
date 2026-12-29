import Foundation
import Testing
@testable import UfuqModels

@Test func meetingBadgeIncludesOutgoingInvitesButOnlyIncomingNeedsMyReply() {
    let counts = MeetingDashboardCounts(states: [.waiting, .responseNeeded, .confirmed,
        .inactive, .past, .declined, .expired, .cancelled, .allDeclined])
    #expect(counts.awaitingResponse == 2)
    #expect(counts.responseNeeded == 1)
    #expect(counts.confirmed == 1)
    #expect(MeetingDashboardCounts(states: [.confirmed]).awaitingResponse == 0)
}

@Test func meetingPermissionsDependOnTimeParticipantAndStatus() {
    let now = Date()
    func meeting(_ status: MeetingRequest.Status, scheduled: Bool? = nil) -> MeetingRequest {
        MeetingRequest(id: "one", projectID: "p", studentID: "s", supervisorID: "t",
                       startsAt: now.addingTimeInterval(600), mode: .campus, agenda: "Plan",
                       createdAt: now, status: status, reply: nil, updatedAt: nil,
                       scheduledBySupervisor: scheduled, teamsLink: nil, rescheduleStartsAt: nil,
                       rescheduleProposedBy: nil, rescheduleResponses: nil, reschedulePendingCount: nil)
    }
    let direct = meeting(.accepted, scheduled: true)
    #expect(direct.isUpcoming(at: now))
    #expect(direct.canChange(to: .cancelled, uid: "t", role: .supervisor, at: now))
    #expect(direct.canChange(to: .cancelled, uid: "s", role: .student, at: now))
    #expect(!direct.canChange(to: .cancelled, uid: "other", role: .supervisor, at: now))
    #expect(!direct.canChange(to: .cancelled, uid: "t", role: .supervisor, at: direct.startsAt))
    #expect(!meeting(.accepted).canChange(to: .cancelled, uid: "t", role: .supervisor, at: now))
    let pending = meeting(.pending)
    #expect(pending.canChange(to: .accepted, uid: "t", role: .supervisor, at: now))
    #expect(pending.canChange(to: .declined, uid: "t", role: .supervisor, at: now))
    #expect(!pending.canChange(to: .accepted, uid: "other", role: .supervisor, at: now))
    #expect(!pending.canChange(to: .accepted, uid: "s", role: .student, at: now))
    #expect(!pending.canChange(to: .declined, uid: "t", role: .supervisor, at: pending.startsAt))
    #expect(meeting(.accepted).canChange(to: .cancelled, uid: "s", role: .student, at: now))
    #expect(!meeting(.accepted).canChange(to: .declined, uid: "t", role: .supervisor, at: now))
    #expect(!meeting(.cancelled).isUpcoming(at: now))
    #expect(!meeting(.declined).isUpcoming(at: now))
}

@Test func meetingTextValidation() {
    #expect(MeetingRequest.validated(" \n ") == nil)
    #expect(MeetingRequest.validated(" Plan \n") == "Plan")
    #expect(MeetingRequest.validated(String(repeating: "a", count: 1001)) == nil)
}

@Test func meetingLinksOnlyOpenTeamsInvitations() {
    #expect(MeetingRequest.teamsURL("https://teams.microsoft.com/l/meetup-join/19%3ameeting_x/0?context=%7B%7D") != nil)
    #expect(MeetingRequest.teamsURL("https://teams.live.com/meet/123?p=abc") != nil)
    for link in ["http://teams.microsoft.com/meet/123", "https://teams.microsoft.com.example.org/meet/123",
                 "https://teams.microsoft.com@other.org/meet/123", "https://teams.microsoft.com/meet/",
                 "https://teams.microsoft.com/meet/abc def", "https://example.org/meet/123"] {
        #expect(MeetingRequest.teamsURL(link) == nil)
    }
}

@Test func teamMeetingResponsesAndJoiningAreIndividual() {
    let now = Date()
    func meeting(cancelled: Bool = false) -> ProjectMeeting {
        ProjectMeeting(id: "m", projectID: "p", organizerID: "partner",
                       participantIDs: ["partner", "student", "supervisor"],
                       responses: ["student": .accepted, "supervisor": .pending],
                       startsAt: now.addingTimeInterval(600), mode: .teams, agenda: "Plan",
                       createdAt: now, cancelled: cancelled, teamsLink: nil, updatedAt: nil,
                       rescheduleStartsAt: nil, rescheduleProposedBy: nil,
                       rescheduleResponses: nil, reschedulePendingCount: nil)
    }
    let item = meeting()
    #expect(item.canRespond(uid: "supervisor", at: now))
    #expect(!item.canRespond(uid: "student", at: now))
    #expect(!item.canRespond(uid: "partner", at: now))
    #expect(!item.canRespond(uid: "supervisor", at: item.startsAt))
    #expect(item.canJoin(uid: "student"))
    #expect(item.canJoin(uid: "partner"))
    #expect(!item.canJoin(uid: "supervisor"))
    #expect(!item.canJoin(uid: "other"))
    #expect(item.canCancel(uid: "partner", at: now))
    #expect(!item.canCancel(uid: "student", at: now))
    #expect(!meeting(cancelled: true).canJoin(uid: "student"))
}

@Test func onlyTheOriginalOrganizerProposesAndInviteesReconfirmReschedules() {
    let now = Date()
    let proposed = now.addingTimeInterval(3600)
    let legacy = MeetingRequest(
        id: "legacy", projectID: "p", studentID: "student", supervisorID: "supervisor",
        startsAt: now.addingTimeInterval(1800), mode: .teams, agenda: "Plan", createdAt: now,
        status: .accepted, reply: nil, updatedAt: nil, scheduledBySupervisor: nil, teamsLink: nil,
        rescheduleStartsAt: nil, rescheduleProposedBy: nil, rescheduleResponses: nil,
        reschedulePendingCount: nil)
    #expect(legacy.canProposeReschedule(uid: "student", role: .student, at: now))
    #expect(!legacy.canProposeReschedule(uid: "supervisor", role: .supervisor, at: now))
    #expect(!legacy.canProposeReschedule(uid: "student", role: .student, at: legacy.startsAt))
    let pending = MeetingRequest(
        id: legacy.id, projectID: legacy.projectID, studentID: legacy.studentID,
        supervisorID: legacy.supervisorID, startsAt: legacy.startsAt, mode: legacy.mode,
        agenda: legacy.agenda, createdAt: legacy.createdAt, status: legacy.status, reply: nil,
        updatedAt: nil, scheduledBySupervisor: nil, teamsLink: nil, rescheduleStartsAt: proposed,
        rescheduleProposedBy: "student", rescheduleResponses: ["supervisor": .pending],
        reschedulePendingCount: 1)
    #expect(pending.canRespondToReschedule(uid: "supervisor", at: now))
    #expect(!pending.canRespondToReschedule(uid: "student", at: now))
    let direct = MeetingRequest(
        id: legacy.id, projectID: legacy.projectID, studentID: legacy.studentID,
        supervisorID: legacy.supervisorID, startsAt: legacy.startsAt, mode: legacy.mode,
        agenda: legacy.agenda, createdAt: legacy.createdAt, status: legacy.status, reply: nil,
        updatedAt: nil, scheduledBySupervisor: true, teamsLink: nil, rescheduleStartsAt: nil,
        rescheduleProposedBy: nil, rescheduleResponses: nil, reschedulePendingCount: nil)
    #expect(direct.canProposeReschedule(uid: "supervisor", role: .supervisor, at: now))
    #expect(direct.canProposeReschedule(uid: "student", role: .student, at: now))
}

@Test func teamRescheduleWaitsForEveryAcceptedInviteeAndBlocksOversizedMeetings() {
    let now = Date()
    func team(_ count: Int = 3, proposal: Bool = false) -> ProjectMeeting {
        let participants = ["organizer"] + (0..<count).map { "invitee-\($0)" }
        let responses = Dictionary(uniqueKeysWithValues: participants.dropFirst().map { ($0, ProjectMeeting.Response.accepted) })
        let rescheduleResponses = proposal
            ? Dictionary(uniqueKeysWithValues: participants.dropFirst().map {
                ($0, MeetingRequest.RescheduleResponse.pending)
            }) : nil
        return ProjectMeeting(
            id: "team", projectID: "p", organizerID: "organizer", participantIDs: participants,
            responses: responses, startsAt: now.addingTimeInterval(3600), mode: .teams,
            agenda: "Plan", createdAt: now, cancelled: false, teamsLink: nil, updatedAt: nil,
            rescheduleStartsAt: proposal ? now.addingTimeInterval(7200) : nil,
            rescheduleProposedBy: proposal ? "organizer" : nil,
            rescheduleResponses: rescheduleResponses, reschedulePendingCount: proposal ? count : nil)
    }
    let meeting = team()
    #expect(meeting.canProposeReschedule(uid: "organizer", at: now))
    #expect(!meeting.canProposeReschedule(uid: "invitee-0", at: now))
    #expect(meeting.canProposeReschedule(uid: "invitee-0", at: now, studentIDs: ["invitee-0"]))
    #expect(!meeting.canProposeReschedule(uid: "outside", at: now, studentIDs: ["outside"]))
    #expect(team(proposal: true).canRespondToReschedule(uid: "invitee-0", at: now))
    #expect(!team(proposal: true).canRespondToReschedule(uid: "organizer", at: now))
    #expect(!team(11).canProposeReschedule(uid: "organizer", at: now))
}

@Test func meetingListStatesDistinguishResponsesAndHistory() {
    let now = Date()
    func legacy(_ status: MeetingRequest.Status, startsAt: Date? = nil, proposal: Bool = false) -> MeetingRequest {
        MeetingRequest(id: "m", projectID: "p", studentID: "student", supervisorID: "supervisor",
                       startsAt: startsAt ?? now.addingTimeInterval(3600), mode: .teams, agenda: "Plan",
                       createdAt: now, status: status, reply: nil, updatedAt: nil,
                       scheduledBySupervisor: nil, teamsLink: nil,
                       rescheduleStartsAt: proposal ? now.addingTimeInterval(7200) : nil,
                       rescheduleProposedBy: proposal ? "student" : nil,
                       rescheduleResponses: proposal ? ["supervisor": .pending] : nil,
                       reschedulePendingCount: proposal ? 1 : nil)
    }
    let pending = legacy(.pending)
    #expect(pending.listState(uid: "student", role: .student, active: true, at: now) == .waiting)
    #expect(pending.listState(uid: "supervisor", role: .supervisor, active: true, at: now) == .responseNeeded)
    let reschedule = legacy(.accepted, proposal: true)
    #expect(reschedule.listState(uid: "student", role: .student, active: true, at: now) == .waiting)
    #expect(reschedule.listState(uid: "supervisor", role: .supervisor, active: true, at: now) == .responseNeeded)
    #expect(legacy(.accepted).listState(uid: "student", role: .student, active: true, at: now) == .confirmed)
    #expect(legacy(.accepted, startsAt: now).listState(uid: "student", role: .student, active: true, at: now) == .past)
    #expect(legacy(.pending, startsAt: now).listState(uid: "student", role: .student, active: true, at: now) == .expired)
    #expect(legacy(.cancelled).listState(uid: "student", role: .student, active: true, at: now) == .cancelled)
    #expect(legacy(.accepted).listState(uid: "student", role: .student, active: false, at: now) == .inactive)
}

@Test func teamMeetingListStatesReflectIndividualResponsesAndRescheduling() {
    let now = Date()
    func team(_ responses: [String: ProjectMeeting.Response], proposal: Bool = false,
              startsAt: Date? = nil) -> ProjectMeeting {
        ProjectMeeting(id: "m", projectID: "p", organizerID: "organizer",
                       participantIDs: ["organizer", "one", "two"], responses: responses,
                       startsAt: startsAt ?? now.addingTimeInterval(3600), mode: .teams,
                       agenda: "Plan", createdAt: now, cancelled: false, teamsLink: nil, updatedAt: nil,
                       rescheduleStartsAt: proposal ? now.addingTimeInterval(7200) : nil,
                       rescheduleProposedBy: proposal ? "organizer" : nil,
                       rescheduleResponses: proposal ? ["one": .accepted, "two": .pending] : nil,
                       reschedulePendingCount: proposal ? 1 : nil)
    }
    let pending = team(["one": .accepted, "two": .pending])
    #expect(pending.listState(uid: "two", active: true, at: now) == .responseNeeded)
    #expect(pending.listState(uid: "one", active: true, at: now) == .waiting)
    #expect(pending.listState(uid: "organizer", active: true, at: now) == .waiting)
    let proposed = team(["one": .accepted, "two": .accepted], proposal: true)
    #expect(proposed.listState(uid: "two", active: true, at: now) == .responseNeeded)
    #expect(proposed.listState(uid: "one", active: true, at: now) == .waiting)
    #expect(proposed.listState(uid: "organizer", active: true, at: now) == .waiting)
    let answered = team(["one": .accepted, "two": .declined])
    #expect(answered.listState(uid: "organizer", active: true, at: now) == .confirmed)
    #expect(answered.listState(uid: "two", active: true, at: now) == .declined)
    #expect(team(["one": .declined, "two": .declined]).listState(uid: "organizer", active: true, at: now) == .allDeclined)
    #expect(team(["one": .accepted, "two": .accepted], startsAt: now)
        .listState(uid: "organizer", active: true, at: now) == .past)
    #expect(team(["one": .accepted, "two": .pending], startsAt: now)
        .listState(uid: "two", active: true, at: now) == .expired)
}

@Test func coordinatorMeetingMarkerIsOptionalForExistingMeetings() throws {
    let meeting = ProjectMeeting(id: "m", projectID: "p", organizerID: "coordinator",
                                 coordinatorOrganized: true, participantIDs: ["coordinator", "student", "supervisor"],
                                 responses: ["student": .pending, "supervisor": .pending],
                                 startsAt: Date().addingTimeInterval(3600), mode: .campus, agenda: "Check in",
                                 createdAt: Date(), cancelled: false, teamsLink: nil, updatedAt: nil,
                                 rescheduleStartsAt: nil, rescheduleProposedBy: nil,
                                 rescheduleResponses: nil, reschedulePendingCount: nil)
    let encoded = try JSONEncoder().encode(meeting)
    let decoded = try JSONDecoder().decode(ProjectMeeting.self, from: encoded)
    #expect(decoded.coordinatorOrganized == true)
    #expect(decoded.canCancel(uid: "coordinator", at: .now))
    #expect(decoded.canRespond(uid: "student", at: .now))
    #expect(decoded.canRespond(uid: "supervisor", at: .now))
    var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    legacy.removeValue(forKey: "coordinatorOrganized")
    let old = try JSONDecoder().decode(ProjectMeeting.self, from: JSONSerialization.data(withJSONObject: legacy))
    #expect(old.coordinatorOrganized == nil)
}
