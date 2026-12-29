import Foundation

public enum LaunchStepKind: String, CaseIterable, Sendable {
    case profile, interests, cv, cvReview
}

public struct LaunchStep: Identifiable, Equatable, Sendable {
    public let kind: LaunchStepKind
    public let isReady: Bool
    public var id: LaunchStepKind { kind }
}

public struct LaunchChecklist: Equatable, Sendable {
    public let steps: [LaunchStep]

    public init(profile: StudentProfile, cvReviewed: Bool) {
        let introduction = profile.introduction.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCV = profile.cv != nil
        steps = [
            LaunchStep(kind: .profile,
                       isReady: profile.contactEmail.contains("@") && !introduction.isEmpty),
            LaunchStep(kind: .interests,
                       isReady: profile.interests.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
            LaunchStep(kind: .cv, isReady: hasCV),
            LaunchStep(kind: .cvReview, isReady: hasCV && cvReviewed)
        ]
    }

    public var readyCount: Int { steps.filter(\.isReady).count }
    public var next: LaunchStepKind? { steps.first { !$0.isReady }?.kind }
}
