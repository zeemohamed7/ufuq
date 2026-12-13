import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class RecommendationsViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    let account: UserAccount
    private(set) var profile: StudentProfile?
    private(set) var state: LoadState = .loading
    private(set) var matches: [RecommendationMatch] = []
    private var opportunities: [String: Opportunity] = [:]

    init(account: UserAccount) { self.account = account }

    func load(profile: StudentProfile?) async {
        self.profile = profile
        matches = []
        // No profile or no consent: do not read anything.
        guard let profile, profile.recommendationConsent else {
            state = .loaded
            return
        }
        state = .loading
        do {
            let db = Firestore.firestore()
            let listings = try await db.collection("opportunities")
                .whereField("status", isEqualTo: "published")
                .getDocuments(source: .server)
            var loaded: [Opportunity] = []
            for document in listings.documents {
                let value = try document.data(as: Opportunity.self)
                guard value.id == document.documentID else { continue }
                loaded.append(value)
            }
            // Skip opportunities the student has already applied to.
            let records = try await db.collection("applications")
                .whereField("studentID", isEqualTo: account.id)
                .getDocuments(source: .server)
            var applied = Set<String>()
            for document in records.documents {
                applied.insert(try document.data(as: Application.self).opportunityID)
            }
            opportunities = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
            matches = RecommendationMatcher.recommend(
                profile: profile, opportunities: loaded, excluding: applied)
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func opportunity(for match: RecommendationMatch) -> Opportunity? {
        opportunities[match.opportunityID]
    }

    // Skill areas the opportunity lists that the profile does not have.
    func gaps(for match: RecommendationMatch) -> [SkillCluster] {
        guard let profile, let opportunity = opportunity(for: match) else { return [] }
        return opportunity.skillClusters.filter { !profile.skills.contains($0) }
    }
}
