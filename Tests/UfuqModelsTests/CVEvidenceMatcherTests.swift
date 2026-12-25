import Testing
@testable import UfuqModels

@Test func verifiesOnlyWholeWordEvidence() {
    let lines = ["Used microscopy to identify species", "Built REST APIs with Express", "Skills: Swift, SwiftUI"]
    let result = CVEvidenceMatcher.match(requirements: ["copy", "REST", "SwiftUI", "Power BI"], cvLines: lines)
    #expect(result.verified.map(\.requirement) == ["REST", "SwiftUI"])
    #expect(result.missing == ["copy", "Power BI"])
    #expect(result.points == 6)
}

@Test func ignoresGenericTermsDuplicatesAndBlanks() {
    let result = CVEvidenceMatcher.match(requirements: ["teamwork", "Swift", "swift", " "], cvLines: ["Swift developer"])
    #expect(result.verified.count == 1)
    #expect(result.missing.isEmpty)
}

@Test func curatedSynonymsCountAsEvidence() {
    let result = CVEvidenceMatcher.match(requirements: ["unit tests"], cvLines: ["Wrote tests with XCTest"])
    #expect(result.verified.first?.kind == .synonym)
}

@Test func pointsAreCapped() {
    let skills = ["Swift", "Java", "Python", "SQL", "React", "Git", "AWS"]
    let result = CVEvidenceMatcher.match(requirements: skills, cvLines: ["Swift Java Python SQL React Git AWS"])
    #expect(result.points == 15)
}
