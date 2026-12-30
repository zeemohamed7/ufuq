import FirebaseFirestore
import Foundation
import UfuqModels

struct AttendanceFollowUp: Identifiable {
    let meeting: AttendanceMeeting
    let project: Project
    let names: [String: String]
    var id: String { meeting.id }
}

@MainActor
enum MeetingAttendanceService {
    static let changed = Notification.Name("UfuqMeetingAttendanceChanged")

    private static func reference(_ meeting: AttendanceMeeting, _ studentID: String) -> FirebaseFirestore.DocumentReference {
        Firestore.firestore().document(meeting.id).collection("attendance").document(studentID)
    }

    static func record(_ meeting: AttendanceMeeting, studentID: String) async throws -> MeetingAttendance? {
        let doc = try await reference(meeting, studentID).getDocument(source: .server)
        return doc.exists ? try doc.data(as: MeetingAttendance.self) : nil
    }

    static func save(_ meeting: AttendanceMeeting, studentID: String, uid: String, role: UserRole,
                     project: Project, status: MeetingAttendance.Status, selected: Set<SkillCluster>) async throws {
        guard meeting.canRecord(uid: uid, role: role, project: project, at: .now),
              meeting.students(in: project, at: .now).contains(studentID) else {
            throw FirebaseProjectService.ReadError.invalidRecord
        }
        let skills = status == .attended && role == .supervisor
            ? SkillCluster.allCases.filter { selected.contains($0) }.map(\.rawValue) : []
        try await reference(meeting, studentID).setData([
            "status": status.rawValue, "recordedBy": uid, "recordedAt": FieldValue.serverTimestamp(),
            "verifiedSkills": skills
        ])
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func followUps(inbox: FirebaseMeetingService.Inbox, team: [ProjectMeeting],
                          uid: String) async throws -> [AttendanceFollowUp] {
        let meetings = inbox.requests.map(AttendanceMeeting.individual) + team.map(AttendanceMeeting.team)
        var pending: [AttendanceFollowUp] = []
        for meeting in meetings {
            try Task.checkCancellation()
            guard let project = inbox.project(meeting.projectID),
                  meeting.canRecord(uid: uid, role: .supervisor, project: project, at: .now) else { continue }
            for student in meeting.students(in: project, at: .now) {
                if try await record(meeting, studentID: student) == nil {
                    pending.append(.init(meeting: meeting, project: project, names: inbox.names))
                    break
                }
            }
        }
        return pending.sorted { $0.meeting.startsAt > $1.meeting.startsAt }
    }
}
