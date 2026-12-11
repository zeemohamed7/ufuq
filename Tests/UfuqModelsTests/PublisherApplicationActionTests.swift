import Testing
@testable import UfuqModels

@Test func publisherActionsCannotChangeFinalStatesOrAcceptForTheStudent() {
    for status in [ApplicationStatus.draft, .submitted, .reviewing, .offered, .accepted, .rejected, .declined, .withdrawn] {
        #expect(PublisherApplicationAction.startReview.canApply(to: status) == (status == .submitted))
        #expect(PublisherApplicationAction.offer.canApply(to: status) == (status == .submitted || status == .reviewing))
        #expect(PublisherApplicationAction.reject.canApply(to: status) == (status == .submitted || status == .reviewing))
    }
    #expect(PublisherApplicationAction.startReview.status == .reviewing)
    #expect(PublisherApplicationAction.offer.status == .offered)
    #expect(PublisherApplicationAction.reject.status == .rejected)
}

@Test func publisherNotificationTextNamesTheOpportunityWithoutPrivateNotes() {
    #expect(PublisherApplicationAction.startReview.notificationMessage(opportunityTitle: "Design placement")
        == "Your application for Design placement is under review.")
    #expect(PublisherApplicationAction.offer.notificationTitle == "You received an offer")
    #expect(PublisherApplicationAction.reject.notificationMessage(opportunityTitle: "Design placement")
        == "Design placement: your application was not selected.")
}
