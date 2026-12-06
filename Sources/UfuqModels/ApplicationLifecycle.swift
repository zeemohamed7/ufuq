/// Student list sections are presentation categories; persisted application statuses stay unchanged.
public enum ApplicationSection: String, CaseIterable, Sendable {
    case active, drafts, history
}

extension ApplicationStatus {
    public var section: ApplicationSection {
        switch self {
        case .draft: .drafts
        case .submitted, .reviewing, .offered: .active
        case .accepted, .rejected, .declined, .withdrawn: .history
        }
    }

    public var canWithdraw: Bool {
        switch self {
        case .submitted, .reviewing, .offered: true
        case .draft, .accepted, .rejected, .declined, .withdrawn: false
        }
    }
}
