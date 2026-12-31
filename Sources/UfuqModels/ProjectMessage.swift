import Foundation

public struct ProjectMessage: Codable, Identifiable, Hashable, Sendable {
    public static let maximumLength = 2_000

    public var id: String
    public var senderID: String
    public var text: String
    public var createdAt: Date?
    public var editedAt: Date?
    public var deletedAt: Date?
    public var mentionIDs: [String]?
    public var membershipEvent: MembershipEvent?

    public struct MembershipEvent: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Hashable, Sendable { case added, removed }
        public let kind: Kind
        public let subjectID: String
        public init(kind: Kind, subjectID: String) {
            self.kind = kind
            self.subjectID = subjectID
        }
    }

    public func isNewer(thanDeletion cutoff: Date?) -> Bool {
        guard let cutoff else { return true }
        guard let createdAt else { return false }
        return createdAt > cutoff
    }

    public func wasRead(through marker: MessageReadPosition) -> Bool {
        guard let createdAt else { return false }
        // The receipt identifies an immutable message even if timestamp decoding rounded differently.
        return id == marker.messageID || MessageReadPosition(createdAt: createdAt, messageID: id) <= marker
    }

    public init(id: String, senderID: String, text: String, createdAt: Date?) {
        self.id = id
        self.senderID = senderID
        self.text = text
        self.createdAt = createdAt
    }

    public static func validatedText(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumLength else { return nil }
        return trimmed
    }
}

public struct MessageReadPosition: Equatable, Comparable, Sendable {
    public let createdAt: Date
    public let messageID: String

    public init(createdAt: Date, messageID: String) {
        self.createdAt = createdAt
        self.messageID = messageID
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.createdAt == rhs.createdAt ? lhs.messageID < rhs.messageID : lhs.createdAt < rhs.createdAt
    }
}

extension ProjectMessage {
    public func continues(_ previous: Self?, calendar: Calendar = .current) -> Bool {
        guard membershipEvent == nil, let previous, previous.membershipEvent == nil, senderID == previous.senderID,
              let date = createdAt, let earlier = previous.createdAt else { return false }
        return calendar.isDate(date, inSameDayAs: earlier)
    }

    public func isUnread(by accountID: String, since lastRead: Date?) -> Bool {
        guard deletedAt == nil, senderID != accountID, let createdAt else { return false }
        return lastRead.map { createdAt > $0 } ?? true
    }

    public func isUnread(by accountID: String, after position: MessageReadPosition?) -> Bool {
        guard deletedAt == nil, senderID != accountID, createdAt != nil else { return false }
        return position.map { !wasRead(through: $0) } ?? true
    }
}
