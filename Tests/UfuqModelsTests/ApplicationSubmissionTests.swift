import Foundation
import Testing
@testable import UfuqModels

@Test func submissionRequiresContentCVConsentEligibilityAndOpenDeadline() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    func message(_ motivation: String = "I would like to apply", cv: Bool = true,
                 consent: Bool = true, eligibility: Bool = true,
                 status: OpportunityStatus = .published, deadline: Date? = nil) -> String? {
        ApplicationSubmissionValidation.message(motivation: motivation, experience: "", consent: consent,
            eligibility: eligibility, hasCV: cv, status: status, deadline: deadline, now: now)
    }
    #expect(message() == nil)
    #expect(message(" \n\t ") != nil)
    #expect(message(cv: false) != nil)
    #expect(message(consent: false) != nil)
    #expect(message(eligibility: false) != nil)
    #expect(message(status: .closed) != nil)
    #expect(message(deadline: now) != nil)
    #expect(message(deadline: now.addingTimeInterval(1)) == nil)
    #expect(message(Array(repeating: "word", count: 250).joined(separator: "\n")) == nil)
    #expect(message(Array(repeating: "word", count: 251).joined(separator: " ")) != nil)
    #expect(message(String(repeating: "a", count: 10_001)) != nil)
}
