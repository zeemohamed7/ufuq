import Foundation

public extension SkillCluster {
    var displayName: String {
        switch self {
        case .communication: "Communication"
        case .teamwork: "Teamwork"
        case .problemSolving: "Problem solving"
        case .planningAndOrganization: "Planning & organisation"
        case .learning: "Learning"
        case .initiativeAndEnterprise: "Initiative & enterprise"
        case .selfManagement: "Self-management"
        case .technology: "Technology"
        }
    }
}

public struct RecommendationMatch: Sendable, Equatable, Identifiable {
    public let opportunityID: String
    public let score: Int
    public let reasons: [String]
    public var id: String { opportunityID }
}

/// Profile-based matching computed on the device from the student's own profile.
/// This is rule-based scoring, not a machine-learning model.
public enum RecommendationMatcher {
    public static let skillPoints = 3
    public static let goalPoints = 4
    public static let interestPoints = 2
    public static let maximumInterestMatches = 2
    
    /// "mobile" -> "Mobile"; anything with its own capitals ("iOS", "UI design") stays as typed.
    public static func displayInterest(_ text: String) -> String {
        guard text == text.lowercased() else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    public static func recommend(
        profile: StudentProfile,
        opportunities: [Opportunity],
        excluding excluded: Set<String> = [],
        now: Date = Date(),
        limit: Int = 5
    ) -> [RecommendationMatch] {
        guard profile.recommendationConsent, limit > 0 else { return [] }
        var scored: [(match: RecommendationMatch, opportunity: Opportunity)] = []

        for opportunity in opportunities {
            guard opportunity.status == .published,
                  !excluded.contains(opportunity.id),
                  opportunity.applicationDeadline.map({ $0 > now }) ?? true
            else { continue }

            var score = 0
            var reasons: [String] = []

            for skill in SkillCluster.allCases
            where profile.skills.contains(skill) && opportunity.skillClusters.contains(skill) {
                score += skillPoints
                reasons.append("Matches your \(skill.displayName) skill")
            }

            if let goal = profile.developmentGoal, opportunity.skillClusters.contains(goal) {
                score += goalPoints
                reasons.append("Helps you grow in \(goal.displayName), your development goal")
            }

            let searchable = [opportunity.title, opportunity.organizationName, opportunity.description]
                .joined(separator: " ")
            var interestMatches = 0
            for interest in profile.interests {
                let term = interest.trimmingCharacters(in: .whitespacesAndNewlines)
                guard interestMatches < maximumInterestMatches, term.count >= 3,
                      searchable.localizedCaseInsensitiveContains(term) else { continue }
                interestMatches += 1
                score += interestPoints
                reasons.append("Related to your interest in \(displayInterest(term))")
            }

            guard score > 0 else { continue }
            scored.append((RecommendationMatch(opportunityID: opportunity.id, score: score,
                                               reasons: reasons), opportunity))
        }

        scored.sort {
            if $0.match.score != $1.match.score { return $0.match.score > $1.match.score }
            let first = $0.opportunity.applicationDeadline ?? .distantFuture
            let second = $1.opportunity.applicationDeadline ?? .distantFuture
            if first != second { return first < second }
            return $0.opportunity.title < $1.opportunity.title
        }
        return scored.prefix(limit).map(\.match)
    }
}
