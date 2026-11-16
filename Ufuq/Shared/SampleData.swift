import Foundation
import UfuqModels

// Deterministic fixtures shared by screens; replace through repositories when the backend is added.
enum SampleData {
    static let opportunities: [Opportunity] = [
        opportunity(id: "demo-mobile", title: "Mobile development placement", organization: "Sample industry partner", type: .clp),
        opportunity(id: "demo-game", title: "Game Lab project", organization: "Bahrain Polytechnic", type: .gameLab),
        opportunity(id: "demo-research", title: "Accessible campus research", organization: "Bahrain Polytechnic", type: .research)
    ]

    private static func opportunity(id: String, title: String, organization: String, type: OpportunityType) -> Opportunity {
        let date = Date(timeIntervalSince1970: 1_794_787_200)
        return Opportunity(id: id, publisherID: "demo-publisher", title: title,
            organizationName: organization, type: type,
            description: "Build practical experience with a supportive team. This sample opportunity demonstrates the discovery and saving flow.",
            location: "Bahrain", arrangement: .hybrid, startDate: nil, endDate: nil,
            applicationDeadline: nil, capacity: 3, eligibility: "Eligible Polytechnic students",
            cvRequired: true, supervisorID: "demo-supervisor", skillClusters: [.technology, .teamwork],
            coverImage: nil, status: .published, createdAt: date, updatedAt: date)
    }
}
