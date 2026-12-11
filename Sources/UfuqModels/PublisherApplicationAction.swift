/// Status transitions available to the opportunity's publisher, not the applicant.
public enum PublisherApplicationAction: String, CaseIterable, Sendable {
    case startReview, shortlist, offer, reject

    public var status: ApplicationStatus {
        switch self {
        case .startReview: .reviewing
        case .shortlist: .shortlisted
        case .offer: .offered
        case .reject: .rejected
        }
    }

    public func canApply(to status: ApplicationStatus) -> Bool {
        switch self {
        case .startReview: status == .submitted
        case .shortlist: status == .submitted || status == .reviewing
        case .offer, .reject: status == .submitted || status == .reviewing || status == .shortlisted
        }
    }

    public var eventMessage: String {
        switch self {
        case .startReview: "The opportunity team is reviewing your application."
        case .shortlist: "Your application has been shortlisted."
        case .offer: "You received an offer for this opportunity."
        case .reject: "Your application was not selected."
        }
    }

    public var notificationTitle: String {
        switch self {
        case .startReview: "Application under review"
        case .shortlist: "Application shortlisted"
        case .offer: "You received an offer"
        case .reject: "Application update"
        }
    }

    public func notificationMessage(opportunityTitle: String) -> String {
        switch self {
        case .startReview: "Your application for \(opportunityTitle) is under review."
        case .shortlist: "Your application for \(opportunityTitle) has been shortlisted."
        case .offer: "\(opportunityTitle): you have received an offer."
        case .reject: "\(opportunityTitle): your application was not selected."
        }
    }
}
