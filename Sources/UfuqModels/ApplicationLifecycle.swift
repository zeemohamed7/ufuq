import Foundation

public enum ApplicantFilter: String, CaseIterable, Sendable {
    case all = "All", toReview = "To review", reviewing = "Under review"
    case shortlisted = "Shortlisted", offered = "Offers", history = "History"

    case pendingAction = "Action queue", followUp = "Follow-up", openOffers = "Open offers"

    public func includes(_ application: Application, at date: Date = .now) -> Bool {
        let status = application.status
        return switch self {
        case .pendingAction: status == .submitted || status == .reviewing || status == .shortlisted
        case .followUp: status == .reviewing || status == .shortlisted
        case .openOffers: status == .offered && application.offer?.isValid(at: date) == true
        case .all: status != .draft
        case .toReview: status == .submitted
        case .reviewing: status == .reviewing
        case .shortlisted: status == .shortlisted
        case .offered: status == .offered
        case .history: status.section == .history
        }
    }
}

/// Student list sections are presentation categories; persisted application statuses stay unchanged.
public enum ApplicationSection: String, CaseIterable, Sendable {
    case active, drafts, history
}

extension ApplicationStatus {
    public var section: ApplicationSection {
        switch self {
        case .draft: .drafts
        case .submitted, .reviewing, .shortlisted, .offered: .active
        case .accepted, .rejected, .declined, .withdrawn: .history
        }
    }

    public var canWithdraw: Bool {
        switch self {
        case .submitted, .reviewing, .shortlisted: true
        case .draft, .offered, .accepted, .rejected, .declined, .withdrawn: false
        }
    }
}
