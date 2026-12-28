import Foundation
import PDFKit
import UfuqModels

enum CVTextReader {

    /// Plain text of the PDF, or nil if it is empty or a scan with no text layer.
    static func text(from data: Data) -> String? {
        guard let document = PDFDocument(data: data),
              let raw = document.string else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 200 ? trimmed : nil
    }

    static func lines(of text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Drops lines with contact details before anything goes to the model.
    static func withoutContactDetails(_ text: String) -> String {
        let patterns = [
            "[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}",   // email
            "\\+?\\d[\\d\\s().-]{7,}\\d",               // phone number
            "https?://|www\\.|linkedin\\.com|github\\.com", // links
            "(?i)date of birth|\\bDOB\\b|nationality"
        ]
        return lines(of: text).filter { line in
            !patterns.contains { line.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
        }.joined(separator: "\n")
    }

    /// Skills the model found in the CV that really appear in the CV text.
    static func verifiedSkills(cvText: String) async throws -> [String] {
        let cvLines = lines(of: cvText)
        let claimed = try await SkillExtractor.skills(fromCV: withoutContactDetails(cvText))
        return claimed.filter { skill in
            cvLines.contains { PhraseMatcher.contains(skill, in: $0) }
        }
    }
}
