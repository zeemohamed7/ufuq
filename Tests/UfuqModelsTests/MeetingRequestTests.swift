import Foundation
import Testing
@testable import UfuqModels

@Test func meetingPermissionsDependOnTimeParticipantAndStatus() {
    let now = Date()
    func meeting(_ status: MeetingRequest.Status) -> MeetingRequest {
        MeetingRequest(id: "one", projectID: "p", studentID: "s", supervisorID: "t",
                       startsAt: now.addingTimeInterval(600), mode: .campus, agenda: "Plan",
                       createdAt: now, status: status, reply: nil, updatedAt: nil)
    }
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
