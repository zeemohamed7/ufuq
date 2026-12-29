import Foundation
import Testing
@testable import UfuqModels

@Test func legacyRequirementRetainsLegacyPolicy() throws {
    let legacy = try JSONDecoder().decode(StageSubmissionRequirement.self, from: Data(#"{"title":"Proposal","type":"pdf"}"#.utf8))
    #expect(legacy.isRequired == nil)
    #expect(!legacy.optional)
    var field = StageSubmissionRequirement(title: "Notes", type: .text)
    field.optional = true
    let roundTrip = try JSONDecoder().decode(StageSubmissionRequirement.self, from: JSONEncoder().encode(field))
    #expect(roundTrip.isRequired == false)
}

@Test func requiredAndOptionalFieldsUsePinnedLabelsAndTypes() {
    let fields: [StageSubmissionRequirement] = [
        .init(title: "Scope", type: .text), .init(title: "Notes", type: .text, isRequired: false),
        .init(title: "Evidence", type: .pdf, isRequired: false)
    ]
    let answers: [StageFieldResponse] = [.init(title: "Scope", type: .text, text: "Build a prototype"),
        .init(title: "Notes", type: .text, text: ""), .init(title: "Evidence", type: .pdf, text: "")]
    #expect(StageFieldPolicy.isValid(requirements: fields, responses: answers, hasPDF: false))
    #expect(!StageFieldPolicy.isValid(requirements: fields, responses: Array(answers.dropLast()), hasPDF: false))
    var wrong = answers
    wrong[0] = .init(title: "Scope", type: .text, text: " \n ")
    #expect(!StageFieldPolicy.isValid(requirements: fields, responses: wrong, hasPDF: true))
    wrong[0] = .init(title: "Changed label", type: .text, text: "Scope")
    #expect(!StageFieldPolicy.isValid(requirements: fields, responses: wrong, hasPDF: true))
    wrong = answers; wrong[1] = .init(title: "Notes", type: .text, text: String(repeating: "a", count: 5001))
    #expect(!StageFieldPolicy.isValid(requirements: fields, responses: wrong, hasPDF: true))
    var requiredPDF = fields; requiredPDF[2].isRequired = true
    #expect(!StageFieldPolicy.isValid(requirements: requiredPDF, responses: answers, hasPDF: false))
    #expect(StageFieldPolicy.isValid(requirements: requiredPDF, responses: answers, hasPDF: true))
    #expect(!StageFieldPolicy.isValid(requirements: [], responses: [], hasPDF: false))
}

@Test func preReviewEditsDoNotCountAsSupervisorFeedback() throws {
    let json = #"{"id":"m","projectID":"p","studentID":"s","stage":"launch","instructions":"","requiredEvidence":[],"reviewerID":"t","status":"pendingReview","currentVersion":2,"feedbackRecorded":false}"#
    var milestone = try JSONDecoder().decode(Milestone.self, from: Data(json.utf8))
    #expect(!milestone.hasSupervisorFeedback)
    milestone.feedbackRecorded = true
    #expect(milestone.hasSupervisorFeedback)
    milestone.feedbackRecorded = false
    milestone.status = .approved
    #expect(milestone.hasSupervisorFeedback)
}
