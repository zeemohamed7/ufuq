import Foundation

/// Read-only presentation of one student's already-authorized milestone records.
/// Does not create stages, infer approvals, or change persisted data.
public struct JourneyTimeline: Sendable {
    public let milestones: [Milestone]

    public init(milestones: [Milestone]) {
        self.milestones = milestones.sorted {
            let left = JourneyStage.allCases.firstIndex(of: $0.stage)!
            let right = JourneyStage.allCases.firstIndex(of: $1.stage)!
            if left != right { return left < right }
            if $0.dueAt != $1.dueAt { return ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
            return $0.id < $1.id
        }
    }

    public var applicableCount: Int { milestones.filter { $0.status != .notApplicable }.count }
    public var approvedCount: Int { milestones.filter { $0.status == .approved }.count }
    public var progress: Double? { JourneyProgress.fraction(for: milestones) }

    /// Prefer work that has started over future stages, even if a preceding stage is still upcoming.
    public var current: Milestone? {
        milestones.first {
            $0.status == .inProgress || $0.status == .pendingReview || $0.status == .changesRequested
        } ?? milestones.first { $0.status == .upcoming }
    }
}
