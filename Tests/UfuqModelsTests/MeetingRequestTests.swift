import Foundation
import Testing
@testable import UfuqModels

@Test func meetingPermissionsDependOnTimeParticipantAndStatus() {
    let now = Date()
    func meeting(_ status: MeetingRequest.Status, scheduled: Bool? = nil) -> MeetingRequest {
        MeetingRequest(id: "one", projectID: "p", studentID: "s", supervisorID: "t",
                       startsAt: now.addingTimeInterval(600), mode: .campus, agenda: "Plan",
                       createdAt: now, status: status, reply: nil, updatedAt: nil, scheduledBySupervisor: scheduled, teamsLink: nil)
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
