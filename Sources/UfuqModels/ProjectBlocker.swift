import Foundation

public struct ProjectBlocker: Codable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case open, resolved }
    public enum Category: String, Codable, CaseIterable, Sendable {
        case technicalIssue, supervisorRelatedIssue, workplaceIssue, teamConflict, timeManagement, other

        public var title: String {
            switch self {
            case .technicalIssue: "Technical issue"
            case .supervisorRelatedIssue: "Supervisor-related issue"
            case .workplaceIssue: "Workplace issue"
            case .teamConflict: "Team conflict"
            case .timeManagement: "Time management"
            case .other: "Other"
            }
        }
    }

    public enum Urgency: String, Codable, CaseIterable, Sendable {
        case low, medium, high

        public var title: String {
            switch self {
            case .low: "Low"
            case .medium: "Medium"
            case .high: "High"
            }
        }

        public var description: String {
            switch self {
            case .low: "Can continue working."
            case .medium: "Progress is affected."
            case .high: "Cannot continue working."
            }
        }

        fileprivate var priority: Int {
            switch self {
            case .high: 3
            case .medium: 2
            case .low: 1
            }
        }
    }

    public struct Attachment: Codable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let byteCount: Int
        public let encryptedURL: String
        public let key: Data
    }

    public static let attachmentLimit = 3
    public let evidence: [Attachment]?
    public let id: String
    public let studentID: String
    public let reportedBy: String?
    public let milestoneID: String?
    public let text: String
    public let createdAt: Date
    public let status: Status
    public let category: Category?
    public let urgency: Urgency?
    public let escalatedAt: Date?
    public let escalatedBy: String?
    public let resolvedAt: Date?
    public let resolvedBy: String?
    public let resolutionNote: String?

    public static let limit = 2000
    public var isEscalated: Bool { escalatedAt != nil && escalatedBy != nil }
    public var isSupervisorInitiated: Bool { reportedBy != nil && reportedBy != studentID }

    public static func prioritizes(_ lhs: ProjectBlocker, over rhs: ProjectBlocker) -> Bool {
        if lhs.status != rhs.status { return lhs.status == .open }
        if lhs.status == .open {
            let leftPriority = lhs.urgency?.priority ?? 0
            let rightPriority = rhs.urgency?.priority ?? 0
            if leftPriority != rightPriority { return leftPriority > rightPriority }
        }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id < rhs.id
    }

    public static func validatedText(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.unicodeScalars.count <= limit else { return nil }
        return text
    }
}
