import Foundation
import Testing
import UfuqModels

private func makeProfile(email: String = "student@example.com",
                         introduction: String = "Hello",
                         interests: [String] = ["Mobile apps"],
                         skills: [SkillCluster] = [.technology],
                         withCV: Bool = true) -> StudentProfile {
    let cv = withCV ? DocumentReference(
        id: "cv", storagePath: "cv/path", fileName: "CV.pdf",
        contentType: "application/pdf", byteCount: 1000, uploadedBy: "student",
        uploadedAt: Date(timeIntervalSince1970: 0)) : nil
    return StudentProfile(id: "student", studentNumber: "ID0001", programme: "Bachelor of ICT",
        cohortID: "cohort", contactEmail: email, introduction: introduction,
        interests: interests, skills: skills, developmentGoal: nil, cv: cv,
        recommendationConsent: true, updatedAt: Date(timeIntervalSince1970: 0))
}

@Test func emptyProfileHasNothingReady() {
    let checklist = LaunchChecklist(
        profile: makeProfile(email: "", introduction: "  ", interests: [], skills: [], withCV: false),
        cvReviewed: false)
    #expect(checklist.readyCount == 0)
    #expect(checklist.next == .profile)
}

@Test func completeProfileWithCVStillNeedsTheReview() {
    let checklist = LaunchChecklist(profile: makeProfile(), cvReviewed: false)
    #expect(checklist.readyCount == 3)
    #expect(checklist.next == .cvReview)
}

@Test func reviewCountsOnlyWhenACVExists() {
    let withoutCV = LaunchChecklist(profile: makeProfile(withCV: false), cvReviewed: true)
    #expect(withoutCV.steps.last?.isReady == false)

    let everything = LaunchChecklist(profile: makeProfile(), cvReviewed: true)
    #expect(everything.readyCount == 4)
    #expect(everything.next == nil)
}


@Test func earnedSkillsAreNotRequiredForLaunchReadiness() {
    let checklist = LaunchChecklist(profile: makeProfile(skills: []), cvReviewed: true)
    #expect(checklist.readyCount == 4)
    #expect(checklist.next == nil)
}

@Test func legacySkillsDoNotReplaceMissingInterests() {
    let checklist = LaunchChecklist(profile: makeProfile(interests: [], skills: [.technology]), cvReviewed: true)
    #expect(checklist.next == .interests)
    #expect(checklist.steps.first { $0.kind == .interests }?.isReady == false)
}

@Test func whitespaceOnlyInterestsAreNotLaunchReady() {
    let checklist = LaunchChecklist(profile: makeProfile(interests: ["  ", "\n"], skills: []), cvReviewed: true)
    #expect(checklist.next == .interests)
}
