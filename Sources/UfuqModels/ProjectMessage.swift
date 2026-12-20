import Foundation

public struct ProjectMessage: Codable, Identifiable, Hashable, Sendable {
    public static let maximumLength = 2_000

    public var id: String
    public var senderID: String
    public var text: String
    public var createdAt: Date?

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
