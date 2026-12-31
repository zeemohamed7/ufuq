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

@Test func openForApplicationsExcludesDraftClosedAndExpiredListings() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    func listing(status: OpportunityStatus = .published, deadline: Date? = nil) -> Opportunity {
        Opportunity(
            id: "opp", publisherID: "publisher", title: "Placement",
            organizationName: "Partner", description: "Description",
            location: "Bahrain", arrangement: .onsite,
            startDate: nil, endDate: nil, applicationDeadline: deadline,
            capacity: nil, eligibility: "Students", cvRequired: false,
            supervisorID: nil, skillClusters: [], coverImage: nil,
            status: status, createdAt: now, updatedAt: now
        )
    }

    #expect(listing().isOpenForApplications(at: now))
    #expect(listing(deadline: now.addingTimeInterval(60)).isOpenForApplications(at: now))
    #expect(!listing(deadline: now).isOpenForApplications(at: now))
    #expect(!listing(deadline: now.addingTimeInterval(-60)).isOpenForApplications(at: now))
    #expect(!listing(status: .closed).isOpenForApplications(at: now))
    #expect(!listing(status: .closed, deadline: now.addingTimeInterval(3_600)).isOpenForApplications(at: now))
    #expect(!listing(status: .draft, deadline: now.addingTimeInterval(3_600)).isOpenForApplications(at: now))
}

@Test func postingContactCanManageOnlyExplicitlySharedPostings() throws {
    var listing = Opportunity(id: "opp", publisherID: "publisher", title: "Placement",
        organizationName: "Partner", description: "Description", location: "Bahrain", arrangement: .onsite,
        startDate: nil, endDate: nil, applicationDeadline: nil, capacity: nil, eligibility: "",
        cvRequired: false, supervisorID: nil, skillClusters: [], coverImage: nil,
        status: .published, createdAt: Date(), updatedAt: Date())
    #expect(listing.canManagePosting("publisher"))
    #expect(!listing.canManagePosting("backup"))
    listing.contactIDs = ["backup"]
    let shared = try JSONDecoder().decode(Opportunity.self, from: JSONEncoder().encode(listing))
    #expect(shared.canManagePosting("backup"))
    #expect(shared.publisherID == "publisher")
    #expect(!shared.canManagePosting("mentor"))
    #expect(!shared.canManagePosting(nil))
}
