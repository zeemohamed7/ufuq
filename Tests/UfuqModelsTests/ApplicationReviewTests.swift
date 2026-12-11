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
