import Foundation

public struct MeetingAttendance: Codable, Sendable {
    public enum Status: String, Codable, Sendable { case attended, absent }
    public let status: Status
    public let recordedBy: String
    public let recordedAt: Date
    public let verifiedSkills: [SkillCluster]

    public init(status: Status, recordedBy: String, recordedAt: Date, verifiedSkills: [SkillCluster]) {
        self.status = status
        self.recordedBy = recordedBy
        self.recordedAt = recordedAt
        self.verifiedSkills = verifiedSkills
    }
}

public enum AttendanceMeeting: Identifiable, Sendable {
    case individual(MeetingRequest)
    case team(ProjectMeeting)

    public var id: String {
        switch self {
        case .individual(let m): "projects/\(m.projectID)/meetingRequests/\(m.id)"
        case .team(let m): "projects/\(m.projectID)/teamMeetings/\(m.id)"
        }
    }

    public var projectID: String {
        switch self {
        case .individual(let m): m.projectID
        case .team(let m): m.projectID
        }
    }

    public var startsAt: Date {
        switch self {
        case .individual(let m): m.startsAt
        case .team(let m): m.startsAt
        }
    }

    public func students(in project: Project, at now: Date) -> [String] {
        guard project.id == projectID, startsAt <= now else { return [] }
        switch self {
        case .individual(let m):
            guard m.status == .accepted, project.studentIDs.contains(m.studentID) else { return [] }
            return [m.studentID]
        case .team(let m):
            guard !m.cancelled, m.responses.values.contains(.accepted) else { return [] }
            return m.participantIDs.filter { project.studentIDs.contains($0) && m.canJoin(uid: $0) }
        }
    }

    public func canRecord(uid: String, role: UserRole, project: Project, at now: Date) -> Bool {
        guard project.status == .active, !students(in: project, at: now).isEmpty,
              !project.studentIDs.contains(uid) else { return false }
        switch self {
        case .individual(let m):
            return role == .supervisor && project.supervisorIDs.contains(uid) && uid == m.supervisorID
        case .team(let m):
            guard m.participantIDs.contains(uid), m.canJoin(uid: uid) else { return false }
            if role == .supervisor { return project.supervisorIDs.contains(uid) }
            guard Set(m.participantIDs).isDisjoint(with: project.supervisorIDs) else { return false }
            if role == .coordinator { return m.coordinatorOrganized == true && m.organizerID == uid }
            return role == .industryPartner && project.industryPartnerIDs.contains(uid)
        }
    }
}
