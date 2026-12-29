import Foundation

/// Lifecycle events on project blockers that deliver workspace alerts.
public enum BlockerNotificationEvent: String, Sendable {
    case reported, escalated, resolved
}

/// Deterministic notification identifiers, copy, and recipient resolution for blocker lifecycle events.
public enum BlockerNotificationContent: Sendable {
    public static func notificationID(
        projectID: String,
        blockerID: String,
        event: BlockerNotificationEvent
    ) -> String {
        "\(projectID)_\(blockerID)_\(event.rawValue)"
    }

    public static func title(for event: BlockerNotificationEvent) -> String {
        switch event {
        case .reported: "Blocker reported"
        case .escalated: "Blocker escalated"
        case .resolved: "Blocker resolved"
        }
    }

    public static func message(for event: BlockerNotificationEvent, projectTitle: String) -> String {
        let name = projectTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        switch event {
        case .reported:
            return name.isEmpty ? "A student reported a blocker." : "A student reported a blocker for \(name)."
        case .escalated:
            return name.isEmpty ? "A blocker was escalated for review." : "A blocker was escalated for \(name)."
        case .resolved:
            return name.isEmpty ? "A reported blocker was marked as resolved." : "A blocker for \(name) was marked as resolved."
        }
    }

    public static func recipientIDs(
        for event: BlockerNotificationEvent,
        actorID: String,
        studentID: String,
        supervisorIDs: [String],
        coordinatorIDs: [String],
        cohortCoordinatorID: String?,
        isEscalated: Bool
    ) -> [String] {
        let candidates: [String]
        switch event {
        case .reported:
            candidates = supervisorIDs
        case .escalated:
            candidates = coordinatorIDs.isEmpty ? (cohortCoordinatorID.map { [$0] } ?? []) : coordinatorIDs
        case .resolved:
            candidates = isEscalated ? [studentID] + supervisorIDs : [studentID]
        }
        return uniqueNotificationRecipients(candidates, excluding: actorID)
    }
}

/// Deterministic notification identifiers, copy, and recipient resolution for partner project approvals.
public enum PartnerDecisionNotificationContent: Sendable {
    public static func notificationID(submissionID: String, kind: PartnerDecisionKind) -> String {
        switch kind {
        case .proposalApproval: "\(submissionID)_partnerApproved"
        case .finalSignOff: "\(submissionID)_partnerSignedOff"
        }
    }

    public static func title(for kind: PartnerDecisionKind) -> String {
        switch kind {
        case .proposalApproval: "Partner approved proposal"
        case .finalSignOff: "Partner final sign-off"
        }
    }

    public static func message(
        for kind: PartnerDecisionKind,
        partnerName: String,
        projectTitle: String,
        recipientIsStudent: Bool
    ) -> String {
        let trimmedPartner = partnerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let actor = trimmedPartner.isEmpty ? "An industry partner" : trimmedPartner
        let name = projectTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .proposalApproval:
            if recipientIsStudent {
                return name.isEmpty
                    ? "\(actor) approved your project proposal."
                    : "\(actor) approved your project proposal for \(name)."
            }
            return name.isEmpty
                ? "\(actor) approved the project proposal."
                : "\(actor) approved the project proposal for \(name)."
        case .finalSignOff:
            if recipientIsStudent {
                return name.isEmpty
                    ? "\(actor) signed off on your final delivery."
                    : "\(actor) signed off on your final delivery for \(name)."
            }
            return name.isEmpty
                ? "\(actor) signed off on the final delivery."
                : "\(actor) signed off on the final delivery for \(name)."
        }
    }

    public static func recipientIDs(
        studentID: String,
        supervisorIDs: [String],
        partnerID: String
    ) -> [String] {
        uniqueNotificationRecipients([studentID] + supervisorIDs, excluding: partnerID)
    }
}

private func uniqueNotificationRecipients(_ candidates: [String], excluding actorID: String) -> [String] {
    var seen = Set<String>()
    return candidates.filter { id in
        !id.isEmpty && id != actorID && seen.insert(id).inserted
    }
}
