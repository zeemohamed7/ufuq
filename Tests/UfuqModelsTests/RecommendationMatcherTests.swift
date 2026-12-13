import Foundation
import Testing
import UfuqModels

private func makeProfile(skills: [SkillCluster] = [], goal: SkillCluster? = nil,
                         interests: [String] = [], consent: Bool = true) -> StudentProfile {
    StudentProfile(id: "student", studentNumber: "ID0001", programme: "Bachelor of ICT",
        cohortID: "cohort", contactEmail: "student@example.com", introduction: "",
        interests: interests, skills: skills, developmentGoal: goal, cv: nil,
        recommendationConsent: consent, updatedAt: Date(timeIntervalSince1970: 0))
}

private func makeOpportunity(_ id: String, title: String = "Placement",
                             skills: [SkillCluster] = [],
                             status: OpportunityStatus = .published,
                             deadline: Date? = nil) -> Opportunity {
    Opportunity(id: id, publisherID: "publisher", title: title, organizationName: "Partner",
        description: "Description", location: "Bahrain", arrangement: .onsite,
        startDate: nil, endDate: nil, applicationDeadline: deadline, capacity: nil,
        eligibility: "Students", cvRequired: false, supervisorID: nil, skillClusters: skills,
        coverImage: nil, status: status, createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0))
}

@Test func noConsentMeansNoRecommendations() {
    let result = RecommendationMatcher.recommend(
        profile: makeProfile(skills: [.technology], consent: false),
        opportunities: [makeOpportunity("a", skills: [.technology])])
    #expect(result.isEmpty)
}

@Test func goalAndSkillMatchesRankHighest() {
    let result = RecommendationMatcher.recommend(
        profile: makeProfile(skills: [.technology], goal: .communication),
        opportunities: [
            makeOpportunity("skillOnly", skills: [.technology]),
            makeOpportunity("both", skills: [.technology, .communication]),
            makeOpportunity("unrelated", skills: [.teamwork])
        ])
    #expect(result.map(\.opportunityID) == ["both", "skillOnly"])
    #expect(result[0].reasons.count == 2)
}

@Test func skipsClosedDraftExpiredAndExcluded() {
    let now = Date(timeIntervalSince1970: 1_000)
    let result = RecommendationMatcher.recommend(
        profile: makeProfile(skills: [.technology]),
        opportunities: [
            makeOpportunity("open", skills: [.technology]),
            makeOpportunity("closed", skills: [.technology], status: .closed),
            makeOpportunity("draft", skills: [.technology], status: .draft),
            makeOpportunity("expired", skills: [.technology],
                            deadline: Date(timeIntervalSince1970: 500)),
            makeOpportunity("applied", skills: [.technology])
        ],
        excluding: ["applied"], now: now)
    #expect(result.map(\.opportunityID) == ["open"])
}

@Test func interestInTitleBecomesAReason() {
    let result = RecommendationMatcher.recommend(
        profile: makeProfile(interests: ["mobile"]),
        opportunities: [makeOpportunity("m", title: "Mobile app internship")])
    #expect(result.first?.reasons == ["Related to your interest in Mobile"])
}

@Test func displayInterestOnlyCapitalisesPlainLowercase() {
    #expect(RecommendationMatcher.displayInterest("mobile") == "Mobile")
    #expect(RecommendationMatcher.displayInterest("iOS") == "iOS")
    #expect(RecommendationMatcher.displayInterest("UI design") == "UI design")
}
