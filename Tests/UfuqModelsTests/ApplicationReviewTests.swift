import Foundation
import Testing
import UfuqModels

@Test func privateReviewKeepsLegacyDatesAndSupportsUpdatedMetadata() throws {
    let legacy = Data(#"{"id":"r","applicationID":"a","reviewerID":"ip","internalNote":"Private","createdAt":0}"#.utf8)
    let original = try JSONDecoder().decode(ApplicationReview.self, from: legacy)
    #expect(original.updatedAt == nil)
    let edited = ApplicationReview(id: original.id, applicationID: original.applicationID,
        reviewerID: original.reviewerID, internalNote: "Updated", createdAt: original.createdAt,
        updatedAt: Date(timeIntervalSince1970: 1_700_000_000))
    let saved = try JSONDecoder().decode(ApplicationReview.self, from: JSONEncoder().encode(edited))
    #expect(saved.createdAt == original.createdAt)
    #expect(saved.updatedAt == edited.updatedAt)
    #expect(saved.internalNote == "Updated")
}

@Test func partnerDashboardFiltersMatchApplicantDestinations() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    func record(_ status: ApplicationStatus, deadline: Date? = nil) -> Application {
        Application(id: "a", opportunityID: "listing", studentID: "student", snapshot: nil,
                    motivation: "", relevantExperience: "", consentedAt: nil, status: status,
                    submittedAt: nil, createdAt: now, updatedAt: now,
                    offer: deadline.map { PlacementOffer(terms: "Placement", responseDeadline: $0) })
    }
    let applications = [record(.draft), record(.submitted), record(.reviewing), record(.shortlisted),
                        record(.offered, deadline: now), record(.offered, deadline: now.addingTimeInterval(60)),
                        record(.offered), record(.accepted, deadline: now.addingTimeInterval(60)), record(.withdrawn)]
    func statuses(_ filter: ApplicantFilter) -> [ApplicationStatus] {
        applications.filter { filter.includes($0, at: now) }.map(\.status)
    }
    #expect(statuses(.all).count == 8)
    #expect(statuses(.pendingAction) == [.submitted, .reviewing, .shortlisted])
    #expect(statuses(.toReview) == [.submitted])
    #expect(statuses(.followUp) == [.reviewing, .shortlisted])
    #expect(statuses(.openOffers) == [.offered])
    #expect(statuses(.offered).count == 3)
    #expect(!ApplicantFilter.openOffers.includes(record(.offered, deadline: now), at: now))
}
