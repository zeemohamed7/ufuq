import Foundation

/// Label for a score range. These describe how much of the listing is covered by the
/// applicant's profile and CV text. They are not a judgement of the applicant.
public enum ApplicantBand: String, Sendable, CaseIterable {
    case strong, good, partial, limited

    public init(score: Int) {
        switch score {
        case 80...: self = .strong
        case 60...: self = .good
        case 40...: self = .partial
        default: self = .limited
        }
    }

    public var title: String {
        switch self {
        case .strong: "Strong"
        case .good: "Good"
        case .partial: "Partial"
        case .limited: "Limited"
        }
    }
}

public enum CVNotAssessedReason: Sendable, Equatable {
    case pending, noCV, unreadable, noListingRequirements, unavailable, downloadFailed

    public var message: String {
        switch self {
        case .pending: "CV analysis in progress."
        case .noCV: "No CV was submitted; profile fit is shown separately."
        case .unreadable: "CV text could not be assessed; profile fit is shown separately."
        case .noListingRequirements:
            "The listing has no skills to check the CV against; profile fit is shown separately."
        case .unavailable: "CV analysis is not available on this device; profile fit is shown separately."
        case .downloadFailed: "The CV could not be downloaded; profile fit is shown separately."
        }
    }
}

public enum CVAssessment: Sendable, Equatable {
    case assessed(CVEvidenceResult)
    case notAssessed(CVNotAssessedReason)
}

/// The score for one applicant against one listing. A missing or unreadable CV is
/// "not assessed", never zero, so those applicants are not pushed down as if they fit badly.
public struct ApplicantScore: Sendable, Equatable {
    public let matchedClusters: [SkillCluster]
    public let listingClusterCount: Int
    public let cv: CVAssessment
    /// 0...100, or nil when the listing declares no skill areas.
    public let clusterScore: Int?
    /// 0...100, or nil when the CV was not assessed.
    public let cvScore: Int?
    /// Combined score. Nil when the CV was not assessed.
    public let overall: Int?

    public var band: ApplicantBand? { overall.map(ApplicantBand.init(score:)) }
    public var profileFit: Int? { clusterScore }
    public var exactCVMatches: Int {
        guard case .assessed(let result) = cv else { return 0 }
        return result.verified.filter { $0.kind == .exact }.count
    }

    public var profileSummary: String? {
        guard listingClusterCount > 0 else { return nil }
        return "Profile skills overlap with \(matchedClusters.count) of \(listingClusterCount) listing skill areas."
    }

    public var cvSummary: String {
        switch cv {
        case .assessed(let result):
            let considered = result.verified.count + result.missing.count
            return "CV text includes \(result.verified.count) of \(considered) skills the listing asks for."
        case .notAssessed(let reason):
            return reason.message
        }
    }

    public static func missingLine(for requirement: String) -> String {
        "No matching evidence was found in the CV text for \u{201C}\(requirement)\u{201D}."
    }
}

public struct ApplicantCandidate: Sendable, Equatable, Identifiable {
    public let id: String
    public let skills: [SkillCluster]
    public let submittedAt: Date
    public var cv: CVAssessment

    public init(id: String, skills: [SkillCluster], submittedAt: Date, cv: CVAssessment) {
        self.id = id
        self.skills = skills
        self.submittedAt = submittedAt
        self.cv = cv
    }
}

public struct RankedApplicant: Sendable, Equatable, Identifiable {
    public let id: String
    public let score: ApplicantScore
    public let submittedAt: Date

    public init(id: String, score: ApplicantScore, submittedAt: Date) {
        self.id = id
        self.score = score
        self.submittedAt = submittedAt
    }
}

public struct ApplicantRanking: Sendable, Equatable {
    /// Applicants whose CV could be assessed, best first.
    public let ranked: [RankedApplicant]
    /// Everyone else. They stay visible, ordered by profile fit.
    public let notRankedFromCV: [RankedApplicant]
    public var all: [RankedApplicant] { ranked + notRankedFromCV }
}

public enum ApplicantMatcher {
    public static let clusterWeight = 0.5
    public static let cvWeight = 0.5

    public static func score(
        applicantSkills: [SkillCluster],
        listingClusters: [SkillCluster],
        cv: CVAssessment
    ) -> ApplicantScore {
        let listingSet = Set(listingClusters)
        let matched = SkillCluster.allCases.filter { listingSet.contains($0) && applicantSkills.contains($0) }
        let clusterValue: Double? = listingSet.isEmpty
            ? nil : 100 * Double(matched.count) / Double(listingSet.count)

        var effectiveCV = cv
        var cvValue: Double?
        if case .assessed(let result) = cv {
            let considered = result.verified.count + result.missing.count
            if considered == 0 {
                effectiveCV = .notAssessed(.noListingRequirements)
            } else {
                let denominator = min(considered, CVEvidenceMatcher.maximumSkills)
                cvValue = 100 * Double(min(result.verified.count, denominator)) / Double(denominator)
            }
        }

        let overallValue: Double?
        switch (clusterValue, cvValue) {
        case (let cluster?, let evidence?): overallValue = clusterWeight * cluster + cvWeight * evidence
        case (nil, let evidence?): overallValue = evidence
        default: overallValue = nil
        }

        return ApplicantScore(
            matchedClusters: matched,
            listingClusterCount: listingSet.count,
            cv: effectiveCV,
            clusterScore: clusterValue.map { Int($0.rounded()) },
            cvScore: cvValue.map { Int($0.rounded()) },
            overall: overallValue.map { Int($0.rounded()) })
    }

    public static func rank(candidates: [ApplicantCandidate], listingClusters: [SkillCluster]) -> ApplicantRanking {
        arrange(candidates.map { candidate in
            RankedApplicant(
                id: candidate.id,
                score: score(applicantSkills: candidate.skills, listingClusters: listingClusters, cv: candidate.cv),
                submittedAt: candidate.submittedAt)
        })
    }

    /// Splits already scored applicants into the ranked group and the "not ranked from CV" group.
    public static func arrange(_ applicants: [RankedApplicant]) -> ApplicantRanking {
        ApplicantRanking(
            ranked: applicants.filter { $0.score.overall != nil }.sorted(by: rankedOrder),
            notRankedFromCV: applicants.filter { $0.score.overall == nil }.sorted(by: profileOrder))
    }

    /// Best score first. Ties: higher profile score, more exact CV matches, earlier application.
    public static func rankedOrder(_ first: RankedApplicant, _ second: RankedApplicant) -> Bool {
        let firstOverall = first.score.overall ?? -1
        let secondOverall = second.score.overall ?? -1
        if firstOverall != secondOverall { return firstOverall > secondOverall }
        let firstCluster = first.score.clusterScore ?? 0
        let secondCluster = second.score.clusterScore ?? 0
        if firstCluster != secondCluster { return firstCluster > secondCluster }
        if first.score.exactCVMatches != second.score.exactCVMatches {
            return first.score.exactCVMatches > second.score.exactCVMatches
        }
        if first.submittedAt != second.submittedAt { return first.submittedAt < second.submittedAt }
        return first.id < second.id
    }

    /// Order shown before any CV has been read: profile fit, then earliest application.
    public static func profileOrder(_ first: RankedApplicant, _ second: RankedApplicant) -> Bool {
        let firstFit = first.score.profileFit ?? -1
        let secondFit = second.score.profileFit ?? -1
        if firstFit != secondFit { return firstFit > secondFit }
        if first.submittedAt != second.submittedAt { return first.submittedAt < second.submittedAt }
        return first.id < second.id
    }
}
