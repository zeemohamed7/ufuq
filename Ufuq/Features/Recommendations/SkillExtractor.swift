import Foundation
import FoundationModels

@Generable
struct ExtractedSkills {
    @Guide(description: "Specific tools, technologies, methods or abilities that are named in the text. Never job titles, verbs or soft-skill words.", .maximumCount(12))
    var skills: [String]
}

enum SkillExtractionError: Error {
    case modelUnavailable
    case unsupportedLanguage
    case failed
}

enum SkillExtractor {

    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// Skills an opportunity listing asks for.
    static func skills(fromListing text: String) async throws -> [String] {
        try await extract(
            intro: "Read the following internship listing and list the specific skills, tools and technologies it asks for.",
            text: text
        )
    }

    /// Skills a student's CV claims. The caller must still verify each one against the CV text.
    static func skills(fromCV text: String) async throws -> [String] {
        try await extract(
            intro: "Read the following CV and list the specific skills, tools and technologies the student has used.",
            text: text
        )
    }

    private static func extract(intro: String, text: String) async throws -> [String] {
        guard isAvailable else { throw SkillExtractionError.modelUnavailable }

        do {
            return try await run(intro: intro, text: text)
        } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
            // Retry once with a shorter text.
            return try await run(intro: intro, text: String(text.prefix(3000)))
        } catch LanguageModelSession.GenerationError.unsupportedLanguageOrLocale {
            throw SkillExtractionError.unsupportedLanguage
        } catch {
            throw SkillExtractionError.failed
        }
    }

    private static func run(intro: String, text: String) async throws -> [String] {
        let session = LanguageModelSession()
        let prompt = "\(intro) Do not include job titles, verbs or generic words like teamwork or communication.\n\n\(text)"
        let response = try await session.respond(
            to: prompt,
            generating: ExtractedSkills.self,
            options: GenerationOptions(samplingMode: .greedy)
        )
        return response.content.skills
    }
}
