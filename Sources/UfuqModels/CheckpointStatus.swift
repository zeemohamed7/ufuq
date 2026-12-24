import Foundation

extension Milestone {
    /// A submitted revision is waiting on its reviewer, so its deadline no longer
    /// represents an outstanding student submission.
    public func isSubmissionOverdue(at now: Date) -> Bool {
        guard status == .inProgress || status == .upcoming || status == .changesRequested,
              let dueAt else { return false }
        return dueAt < now
    }
}
