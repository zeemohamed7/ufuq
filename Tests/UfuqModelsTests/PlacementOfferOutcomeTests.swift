import Foundation
import Testing
@testable import UfuqModels

private let decisionTime = Date(timeIntervalSince1970: 1000)
private func outcomeApplication(_ status: ApplicationStatus, deadline: Date? = nil) -> Application {
    Application(id: "application", opportunityID: "opportunity", studentID: "student", snapshot: nil,
                motivation: "", relevantExperience: "", consentedAt: nil, status: status,
                submittedAt: nil, createdAt: .distantPast, updatedAt: decisionTime,
                offer: deadline.map { PlacementOffer(terms: "Placement terms", responseDeadline: $0) })
}

@Test func unansweredOfferExpiresAtItsDeadlineWithoutChangingStoredState() {
    let application = outcomeApplication(.offered, deadline: decisionTime)
    #expect(PlacementOfferOutcome.resolve(application, at: decisionTime.addingTimeInterval(-1)) == .awaitingResponse)
    #expect(PlacementOfferOutcome.resolve(application, at: decisionTime) == .expired)
    #expect(application.status == .offered)
}

@Test func acceptedAndDeclinedOffersDoNotBecomeExpiredLater() {
    #expect(PlacementOfferOutcome.resolve(outcomeApplication(.accepted, deadline: .distantPast), at: .distantFuture) == .accepted)
    #expect(PlacementOfferOutcome.resolve(outcomeApplication(.declined, deadline: .distantPast), at: .distantFuture) == .declined)
    #expect(PlacementOfferOutcome.resolve(outcomeApplication(.withdrawn, deadline: .distantPast), at: .distantFuture) == .withdrawn)
}

@Test func rejectionUsesRecordedDecisionTimeRatherThanTodaysDate() {
    #expect(PlacementOfferOutcome.resolve(outcomeApplication(.rejected, deadline: decisionTime), at: .distantFuture) == .expired)
    #expect(PlacementOfferOutcome.resolve(outcomeApplication(.rejected, deadline: decisionTime.addingTimeInterval(1)),
                                         at: .distantFuture) == .notSelected)
    #expect(PlacementOfferOutcome.resolve(outcomeApplication(.rejected), at: .distantFuture) == .notSelected)
}

@Test func unfinishedApplicationsAndMissingOfferTermsDoNotInventAnOfferOutcome() {
    for status in [ApplicationStatus.draft, .submitted, .reviewing, .shortlisted, .offered] {
        #expect(PlacementOfferOutcome.resolve(outcomeApplication(status), at: .distantFuture) == nil)
    }
}
