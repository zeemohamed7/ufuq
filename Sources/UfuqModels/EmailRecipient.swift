import Foundation

/// A single contact address, encoded as data rather than mail header parameters.
public struct EmailRecipient: Sendable {
    public let address: String

    public init?(_ raw: String) {
        let address = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }),
              !address.contains(where: { $0.isWhitespace || ",;".contains($0) }),
              address.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        self.address = address
    }

    public enum Client: String, CaseIterable, Sendable {
        case system = "Default email app"
        case gmail = "Gmail"
        case outlook = "Outlook"
    }

    public func composeURL(for client: Client) -> URL? {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "@-._~"))
        guard let encoded = address.addingPercentEncoding(withAllowedCharacters: safe) else { return nil }
        switch client {
        case .system: return URL(string: "mailto:" + encoded)
        case .gmail: return URL(string: "googlegmail:///co?to=" + encoded)
        case .outlook: return URL(string: "ms-outlook://compose?to=" + encoded)
        }
    }
}
