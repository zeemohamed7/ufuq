import Foundation

/// One requirement from a listing that was found in the student's CV.
public struct SkillEvidence: Sendable, Equatable {
    public enum Kind: Sendable { case exact, synonym }
    public let requirement: String
    public let cvLine: String
    public let kind: Kind
}

public struct CVEvidenceResult: Sendable, Equatable {
    public let verified: [SkillEvidence]
    public let missing: [String]
    public var points: Int {
        min(verified.count, CVEvidenceMatcher.maximumSkills) * CVEvidenceMatcher.pointsPerSkill
    }
}

/// Checks skills that a listing asks for against the real text of the student's CV.
/// Nothing counts unless it is found in the CV text, so a model cannot invent evidence.
public enum CVEvidenceMatcher {
    public static let pointsPerSkill = 3
    public static let maximumSkills = 5

    static let stopList: Set<String> = [
        "communication", "teamwork", "team", "responsible", "support", "work", "experience",
        "develop", "intern", "internship", "skills", "ability", "knowledge", "present",
        // Field names, not skills: they appear in CV headings and prove nothing.
        "software engineering", "software development", "software developer"
    ]

    /// Narrow, reviewable equivalents. Keys are lowercase.
    static let synonyms: [String: [String]] = [
        "unit tests": ["unit testing", "xctest", "junit"],
        "rest": ["restful"],
        "rest api": ["restful api", "rest apis"],
        "rest apis": ["restful api", "rest api"],
        "javascript": ["js"],
        "machine learning": ["ml"],
        "user interface": ["ui"]
    ]

    public static func match(requirements: [String], cvLines: [String]) -> CVEvidenceResult {
        var verified: [SkillEvidence] = []
        var missing: [String] = []
        var seen = Set<String>()

        for raw in requirements {
            let requirement = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = requirement.lowercased()
            guard requirement.count >= 2, !stopList.contains(key), seen.insert(key).inserted else { continue }

            if let line = cvLines.first(where: { PhraseMatcher.contains(requirement, in: $0) }) {
                verified.append(SkillEvidence(requirement: requirement, cvLine: line, kind: .exact))
            } else if let line = cvLines.first(where: { line in
                (synonyms[key] ?? []).contains { PhraseMatcher.contains($0, in: line) }
            }) {
                verified.append(SkillEvidence(requirement: requirement, cvLine: line, kind: .synonym))
            } else {
                missing.append(requirement)
            }
        }
        return CVEvidenceResult(verified: verified, missing: missing)
    }
}
