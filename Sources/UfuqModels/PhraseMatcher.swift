import Foundation

/// Decides whether a phrase such as "SwiftUI" or "unit tests" appears in a line of CV text
/// as a whole phrase, so "copy" does not match "microscopy" and "REST" does not match "restaurant".
public enum PhraseMatcher {
    /// Lowercase tokens. Letters and digits form tokens; "+", "#" and "." stay inside a token
    /// so C++, C# and Node.js survive.
    static func tokens(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var result: [String] = []
        var current = ""
        for character in folded {
            if character.isLetter || character.isNumber || "+#.".contains(character) {
                current.append(character)
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
            .filter { !$0.isEmpty }
    }

    public static func contains(_ phrase: String, in line: String) -> Bool {
        let needle = tokens(phrase)
        let haystack = tokens(line)
        guard !needle.isEmpty, needle.count <= haystack.count else { return false }
        for start in 0...(haystack.count - needle.count)
        where Array(haystack[start..<start + needle.count]) == needle {
            return true
        }
        return false
    }
}
