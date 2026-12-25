import Foundation

public struct ProjectMeeting: Codable, Identifiable, Sendable {
    public enum Response: String, Codable, Sendable {
        case pending, accepted, declined
    }

    public let id: String
    public let projectID: String
    public let organizerID: String
    public var coordinatorOrganized: Bool? = nil
    public let participantIDs: [String]
    public let responses: [String: Response]
    public let startsAt: Date
    public let mode: MeetingRequest.Mode
    public let agenda: String
    public let createdAt: Date
    public let cancelled: Bool
    public let teamsLink: String?
    public let updatedAt: Date?
    public let rescheduleStartsAt: Date?
    public let rescheduleProposedBy: String?
    public let rescheduleResponses: [String: MeetingRequest.RescheduleResponse]?
    public let reschedulePendingCount: Int?

    public func listState(uid: String, active: Bool, at now: Date) -> MeetingListState {
        if cancelled { return .cancelled }
        if responses[uid] == .declined { return .declined }
        if !active { return .inactive }
        if !responses.isEmpty && responses.values.allSatisfy({ $0 == .declined }) { return .allDeclined }
        if startsAt <= now { return responses[uid] == .pending ? .expired : .past }
        if canRespond(uid: uid, at: now) || canRespondToReschedule(uid: uid, at: now) {
            return .responseNeeded
        }
        if rescheduleStartsAt != nil || responses.values.contains(.pending) { return .waiting }
        return .confirmed
    }

    public func canProposeReschedule(uid: String, at now: Date, studentIDs: [String] = []) -> Bool {
        !cancelled && startsAt > now && rescheduleStartsAt == nil &&
            (organizerID == uid || (studentIDs.contains(uid) && participantIDs.contains(uid) && responses[uid] == .accepted)) &&
            participantIDs.count <= 11 && responses.values.allSatisfy { $0 == .accepted }
    }

    public func canRespondToReschedule(uid: String, at now: Date) -> Bool {
        !cancelled && startsAt > now && rescheduleStartsAt != nil &&
            rescheduleProposedBy != uid && rescheduleResponses?[uid] == .pending
    }

    public func canRespond(uid: String, at now: Date) -> Bool {
        !cancelled && startsAt > now && uid != organizerID && responses[uid] == .pending
    }

    public func canCancel(uid: String, at now: Date) -> Bool {
        !cancelled && startsAt > now && organizerID == uid &&
            participantIDs.count <= 11 && rescheduleStartsAt == nil
    }

    public func canJoin(uid: String) -> Bool {
        !cancelled && (uid == organizerID || responses[uid] == .accepted)
    }
}
