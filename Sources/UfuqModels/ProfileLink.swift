import Foundation

public enum ProfileLinkKind: Sendable {
    case github, linkedIn

    var hosts: Set<String> {
        switch self {
        case .github: ["github.com", "www.github.com"]
        case .linkedIn: ["linkedin.com", "www.linkedin.com"]
        }
    }
}

/// Checks a profile link before it is saved. Returns the cleaned link,
/// or nil when it is not an https link to the right site.
public enum ProfileLink {
    public static let maximumLength = 200

    public static func normalized(_ raw: String, kind: ProfileLinkKind) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard text.count <= maximumLength,
              !text.contains(where: \.isWhitespace),
              let parts = URLComponents(string: text),
              parts.scheme == "https",
              let host = parts.host?.lowercased(),
              kind.hosts.contains(host),
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              !parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
        else { return nil }
        return text
    }
}
