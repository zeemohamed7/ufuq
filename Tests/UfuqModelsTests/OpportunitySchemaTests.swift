import Foundation
import Testing
import UfuqModels

@Test func opportunityDecodesWithoutTypeAndNeverEncodesIt() throws {
    let record = """
    {
      "id": "placement", "publisherID": "publisher", "title": "Placement",
      "organizationName": "Partner", "description": "Placement description",
      "location": "Bahrain", "arrangement": "onsite", "eligibility": "Students",
      "cvRequired": true, "skillClusters": ["technology"], "status": "draft",
      "createdAt": 0, "updatedAt": 0
    }
    """
    let opportunity = try JSONDecoder().decode(Opportunity.self, from: Data(record.utf8))
    #expect(opportunity.id == "placement")
    #expect(opportunity.arrangement == .onsite)
    let encoded = try JSONEncoder().encode(opportunity)
    let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(fields["type"] == nil)
    #expect(fields["title"] as? String == "Placement")
}
