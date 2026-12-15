import Foundation

public struct BulkEmailReview: Equatable, Sendable {
    public let detectedCount: Int
    public let emails: [String]
    public let invalidEmails: [String]
    public let duplicateEmails: [String]

    public init(text: String) {
        let tokens = text.split { $0.isNewline || $0 == "," || $0 == ";" }
        var detectedCount = 0
        var emails = [String]()
        var invalidEmails = [String]()
        var duplicateEmails = [String]()
        var seen = Set<String>()

        for token in tokens {
            let entered = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !entered.isEmpty else { continue }
            detectedCount += 1
            let email = entered.lowercased()
            guard Self.isValidEmail(email) else {
                invalidEmails.append(entered)
                continue
            }
            guard seen.insert(email).inserted else {
                duplicateEmails.append(email)
                continue
            }
            emails.append(email)
        }

        self.detectedCount = detectedCount
        self.emails = emails
        self.invalidEmails = invalidEmails
        self.duplicateEmails = duplicateEmails
    }

    private static func isValidEmail(_ email: String) -> Bool {
        email.utf8.count <= 254 &&
            email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }
}
