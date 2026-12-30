import Foundation
import Testing
@testable import UfuqModels

private func evidence(_ requirement: String, kind: SkillEvidence.Kind = .exact) -> SkillEvidence {
    SkillEvidence(requirement: requirement, cvLine: "Used \(requirement)", kind: kind)
}

private func cv(verified: Int, missing: Int, kind: SkillEvidence.Kind = .exact) -> CVAssessment {
    .assessed(CVEvidenceResult(
        verified: (0..<verified).map { evidence("skill\($0)", kind: kind) },
        missing: (0..<missing).map { "gap\($0)" }))
}

private let day = Date(timeIntervalSince1970: 1_800_000_000)

@Test func clusterScoreIsTheShareOfListingAreasCovered() {
    let score = ApplicantMatcher.score(
        applicantSkills: [.technology, .teamwork, .learning],
        listingClusters: [.technology, .problemSolving, .teamwork, .communication],
        cv: .notAssessed(.noCV))
    #expect(score.clusterScore == 50)
    #expect(score.matchedClusters == [.teamwork, .technology])
    #expect(score.profileSummary == "Profile skills overlap with 2 of 4 listing skill areas.")
}

@Test func listingWithoutSkillAreasIsNotScoredOnProfile() {
    let score = ApplicantMatcher.score(applicantSkills: [.technology], listingClusters: [], cv: cv(verified: 1, missing: 1))
    #expect(score.clusterScore == nil)
    #expect(score.profileSummary == nil)
    #expect(score.overall == 50)
}

@Test func overallBlendsProfileAndCvEvenly() {
    let score = ApplicantMatcher.score(
        applicantSkills: [.technology], listingClusters: [.technology, .problemSolving],
        cv: cv(verified: 3, missing: 1))
    #expect(score.clusterScore == 50)
    #expect(score.cvScore == 75)
    #expect(score.overall == 63)
    #expect(score.band == .good)
}

@Test func cvScoreIsCappedAtFiveRequirements() {
    let score = ApplicantMatcher.score(applicantSkills: [], listingClusters: [.technology], cv: cv(verified: 6, missing: 1))
    #expect(score.cvScore == 100)
}

@Test func unreadableOrMissingCvIsNotAssessedRatherThanZero() {
    let score = ApplicantMatcher.score(applicantSkills: [.technology], listingClusters: [.technology], cv: .notAssessed(.unreadable))
    #expect(score.overall == nil)
    #expect(score.band == nil)
    #expect(score.cvScore == nil)
    #expect(score.profileFit == 100)
    #expect(score.cvSummary == "CV text could not be assessed; profile fit is shown separately.")
}

@Test func assessedCvWithNoRequirementsBecomesNotAssessed() {
    let score = ApplicantMatcher.score(applicantSkills: [.technology], listingClusters: [.technology], cv: cv(verified: 0, missing: 0))
    #expect(score.cv == .notAssessed(.noListingRequirements))
    #expect(score.overall == nil)
}

@Test func bandsUseTheAgreedThresholds() {
    #expect(ApplicantBand(score: 100) == .strong)
    #expect(ApplicantBand(score: 80) == .strong)
    #expect(ApplicantBand(score: 79) == .good)
    #expect(ApplicantBand(score: 60) == .good)
    #expect(ApplicantBand(score: 59) == .partial)
    #expect(ApplicantBand(score: 40) == .partial)
    #expect(ApplicantBand(score: 39) == .limited)
    #expect(ApplicantBand(score: 0) == .limited)
}

@Test func missingLineDescribesTheTextNotTheApplicant() {
    #expect(ApplicantScore.missingLine(for: "Spring Boot")
        == "No matching evidence was found in the CV text for \u{201C}Spring Boot\u{201D}.")
}

@Test func unscoredApplicantsStayVisibleAfterRankedOnes() {
    let listing: [SkillCluster] = [.technology, .problemSolving]
    let candidates = [
        ApplicantCandidate(id: "noCV", skills: [.technology, .problemSolving], submittedAt: day, cv: .notAssessed(.noCV)),
        ApplicantCandidate(id: "weak", skills: [], submittedAt: day, cv: cv(verified: 0, missing: 2)),
        ApplicantCandidate(id: "strong", skills: [.technology, .problemSolving], submittedAt: day, cv: cv(verified: 2, missing: 0)),
        ApplicantCandidate(id: "scan", skills: [.technology], submittedAt: day, cv: .notAssessed(.unreadable))
    ]
    let ranking = ApplicantMatcher.rank(candidates: candidates, listingClusters: listing)
    #expect(ranking.ranked.map(\.id) == ["strong", "weak"])
    #expect(ranking.notRankedFromCV.map(\.id) == ["noCV", "scan"])
    #expect(ranking.all.count == 4)
}

@Test func ties_prefer_profile_then_exact_matches_then_earlier_application() {
    let listing: [SkillCluster] = [.technology]
    let early = day, late = day.addingTimeInterval(3600)
    // Same overall (50): one has the profile, the other has the CV.
    let profileHeavy = ApplicantCandidate(id: "p", skills: [.technology], submittedAt: late, cv: cv(verified: 0, missing: 2))
    let cvHeavy = ApplicantCandidate(id: "c", skills: [], submittedAt: early, cv: cv(verified: 2, missing: 0))
    #expect(ApplicantMatcher.rank(candidates: [cvHeavy, profileHeavy], listingClusters: listing).ranked.map(\.id) == ["p", "c"])

    // Same overall and profile: more exact matches first.
    let exact = ApplicantCandidate(id: "exact", skills: [.technology], submittedAt: late, cv: cv(verified: 1, missing: 1, kind: .exact))
    let synonym = ApplicantCandidate(id: "syn", skills: [.technology], submittedAt: early, cv: cv(verified: 1, missing: 1, kind: .synonym))
    #expect(ApplicantMatcher.rank(candidates: [synonym, exact], listingClusters: listing).ranked.map(\.id) == ["exact", "syn"])

    // Everything equal: earlier application first.
    let first = ApplicantCandidate(id: "b", skills: [.technology], submittedAt: early, cv: cv(verified: 1, missing: 1))
    let second = ApplicantCandidate(id: "a", skills: [.technology], submittedAt: late, cv: cv(verified: 1, missing: 1))
    #expect(ApplicantMatcher.rank(candidates: [second, first], listingClusters: listing).ranked.map(\.id) == ["b", "a"])
}

@Test func profileOrderIsUsedBeforeAnyCvIsRead() {
    let listing: [SkillCluster] = [.technology, .problemSolving]
    let candidates = [
        ApplicantCandidate(id: "low", skills: [], submittedAt: day, cv: .notAssessed(.pending)),
        ApplicantCandidate(id: "high", skills: [.technology, .problemSolving], submittedAt: day, cv: .notAssessed(.pending))
    ]
    let ranking = ApplicantMatcher.rank(candidates: candidates, listingClusters: listing)
    #expect(ranking.ranked.isEmpty)
    #expect(ranking.notRankedFromCV.map(\.id) == ["high", "low"])
}
