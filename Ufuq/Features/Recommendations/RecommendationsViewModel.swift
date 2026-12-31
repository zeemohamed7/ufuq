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

    enum AIStatus: Equatable { case idle, analysing, done, noCV, unavailable }
    private(set) var aiStatus: AIStatus = .idle
    private(set) var evidence: [String: CVEvidenceResult] = [:]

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
            await analyseCV(profile: profile)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    // On-device AI step: read the CV, extract what each listing asks for,
    // and keep only requirements that are verified in the CV text.
    // Results are cached for the app session, so reopening the screen is instant.
    // The CV is re-read only when a new one is uploaded; a listing only when it changes.
    private func analyseCV(profile: StudentProfile) async {
        evidence = [:]
        guard let cv = profile.cv, let url = cv.downloadURL else { aiStatus = .noCV; return }
        guard SkillExtractor.isAvailable else { aiStatus = .unavailable; return }

        let cvKey = "\(cv.id)-\(cv.uploadedAt.timeIntervalSince1970)"
        func listingKey(_ listing: Opportunity) -> String {
            "\(listing.id)-\(listing.updatedAt.timeIntervalSince1970)"
        }
        let needsWork = AnalysisCache.cvLines[cvKey] == nil
            || matches.contains { match in
                guard let listing = opportunities[match.opportunityID] else { return false }
                return AnalysisCache.listingSkills[listingKey(listing)] == nil
            }
        if needsWork { aiStatus = .analysing }

        do {
            if AnalysisCache.cvLines[cvKey] == nil {
                let (data, _) = try await URLSession.shared.data(from: DemoAsset.source(for: url))
                guard let text = CVTextReader.text(from: data) else { aiStatus = .noCV; return }
                AnalysisCache.cvLines[cvKey] = CVTextReader.lines(of: text)
            }
            let cvLines = AnalysisCache.cvLines[cvKey] ?? []
            var extractionFailed = false

            for match in matches {
                guard let listing = opportunities[match.opportunityID] else { continue }
                let key = listingKey(listing)
                if AnalysisCache.listingSkills[key] == nil {
                    let text = [listing.title, listing.description,
                                listing.objectives, listing.deliverables, listing.eligibility]
                        .compactMap { $0 }.joined(separator: "\n")
                    // Only cache successful extractions, so a failure is retried next time.
                    if let found = try? await SkillExtractor.skills(fromListing: text) {
                        // Keep short skill phrases only (drops sentence-like answers).
                        AnalysisCache.listingSkills[key] = found.filter {
                            $0.split(separator: " ").count <= 3
                        }
                    } else {
                        extractionFailed = true
                    }
                }
                evidence[listing.id] = CVEvidenceMatcher.match(
                    requirements: AnalysisCache.listingSkills[key] ?? [], cvLines: cvLines)
            }
            // If the on-device model failed for any listing, do not claim AI matching:
            // fall back to the profile-based results and say so.
            if extractionFailed {
                evidence = [:]
                aiStatus = .unavailable
                return
            }
            // Re-rank: rule score + verified CV points. Ties keep the old order.
            let order = Dictionary(uniqueKeysWithValues: matches.enumerated().map { ($1.id, $0) })
            matches.sort {
                let a = $0.score + (evidence[$0.id]?.points ?? 0)
                let b = $1.score + (evidence[$1.id]?.points ?? 0)
                return a != b ? a > b : order[$0.id]! < order[$1.id]!
            }
            aiStatus = .done
        } catch {
            aiStatus = .unavailable   // network or PDF problem: keep the rule-based results
        }
    }

    func totalScore(for match: RecommendationMatch) -> Int {
        match.score + (evidence[match.opportunityID]?.points ?? 0)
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

// Lives for the app session: the CV text and each listing's skills are worked out once.
@MainActor
private enum AnalysisCache {
    static var cvLines: [String: [String]] = [:]
    static var listingSkills: [String: [String]] = [:]
}
