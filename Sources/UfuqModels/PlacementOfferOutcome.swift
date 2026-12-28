import Foundation

/// Presentation derived from saved state; does not change an application's status.
public enum PlacementOfferOutcome: Sendable, Equatable {
    case awaitingResponse, accepted, declined, expired, notSelected, withdrawn

    public static func resolve(_ application: Application, at now: Date) -> Self? {
        switch application.status {
        case .accepted: return .accepted
        case .declined: return .declined
        case .withdrawn: return .withdrawn
        case .rejected:
            // Use the recorded decision time, not today's date: a rejection that
            // preceded the deadline must not later be relabelled as an expiry.
            if let offer = application.offer, offer.responseDeadline <= application.updatedAt { return .expired }
            return .notSelected
        case .offered:
            guard let offer = application.offer else { return nil }
            return offer.responseDeadline <= now ? .expired : .awaitingResponse
        default: return nil
        }
    }
}
