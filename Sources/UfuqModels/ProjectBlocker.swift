import Foundation

public struct ProjectBlocker: Codable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case open, resolved }
    public let id: String
    public let studentID: String
    public let text: String
    public let createdAt: Date
    public let status: Status
    public let resolvedAt: Date?
    public let resolvedBy: String?
    public let resolutionNote: String?

    public static let limit = 2000

    public static func validatedText(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.unicodeScalars.count <= limit else { return nil }
        return text
    }
}
