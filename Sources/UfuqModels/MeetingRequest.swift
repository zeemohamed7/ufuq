import Foundation

public struct MeetingRequest: Codable, Identifiable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable { case teams, campus }
    public enum Status: String, Codable, Sendable { case pending, accepted, declined, cancelled }

    public let id: String
    public let projectID: String
    public let studentID: String
    public let supervisorID: String
    public let startsAt: Date
    public let mode: Mode
    public let agenda: String
    public let createdAt: Date
    public let status: Status
    public let reply: String?
    public let updatedAt: Date?

    public let scheduledBySupervisor: Bool?

    public let teamsLink: String?

    public static func teamsURL(_ link: String?) -> URL? {
        guard let link, link.utf8.count <= 2048,
              link.range(of: #"^https://teams[.](microsoft|live)[.]com/(meet|l/meetup-join)/[a-zA-Z0-9_%+-][!-~]*\z"#,
                         options: .regularExpression) != nil,
              let url = URL(string: link), ["teams.microsoft.com", "teams.live.com"].contains(url.host)
        else { return nil }
        return url
    }

    public static let limit = 1000
    public static func validated(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.unicodeScalars.count > limit ? nil : trimmed
    }

    public func isUpcoming(at now: Date) -> Bool {
        startsAt > now && (status == .pending || status == .accepted)
    }

    public func canChange(to next: Status, uid: String, role: UserRole, at now: Date) -> Bool {
        guard isUpcoming(at: now) else { return false }
        switch role {
        case .student: return uid == studentID && next == .cancelled
        case .supervisor:
            guard uid == supervisorID else { return false }
            if status == .accepted { return scheduledBySupervisor == true && next == .cancelled }
            return status == .pending && (next == .accepted || next == .declined)
        default: return false
        }
    }
}
