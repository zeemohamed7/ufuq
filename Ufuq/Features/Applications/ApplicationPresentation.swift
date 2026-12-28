import SwiftUI
import UfuqModels

extension ApplicationStatus {
    var applicationTitle: String {
        switch self {
        case .draft: "Draft"
        case .submitted: "Submitted"
        case .reviewing: "Under review"
        case .shortlisted: "Shortlisted"
        case .offered: "Offer received"
        case .accepted: "Accepted"
        case .rejected: "Not selected"
        case .declined: "Offer declined"
        case .withdrawn: "Withdrawn"
        }
    }
}

extension SkillCluster {
    var applicationTitle: String {
        switch self {
        case .communication: "Communication"
        case .teamwork: "Teamwork"
        case .problemSolving: "Problem solving"
        case .planningAndOrganization: "Planning and organization"
        case .learning: "Learning"
        case .initiativeAndEnterprise: "Initiative and enterprise"
        case .selfManagement: "Self-management"
        case .technology: "Technology"
        }
    }
}


extension ApplicationSection {
    var title: String {
        switch self {
        case .active: "Active"
        case .drafts: "Drafts"
        case .history: "History"
        }
    }
}

extension ApplicationStatus {
    var nextActionTitle: String {
        switch self {
        case .draft: "Continue draft"
        case .offered, .accepted, .declined: "View offer status"
        case .submitted, .reviewing, .shortlisted: "View status"
        case .rejected, .withdrawn: "View details"
        }
    }

    var studentGuidance: String {
        switch self {
        case .draft: "Finish your application and review it when you are ready."
        case .submitted: "Your application has been submitted. Check here for a review update."
        case .reviewing: "The opportunity team is reviewing your application."
        case .shortlisted: "You have been shortlisted. Check here for the team's decision."
        case .offered: "Review the placement terms and response deadline."
        case .accepted: "You accepted the placement offer."
        case .rejected: "You were not selected for this opportunity."
        case .declined: "You declined this offer."
        case .withdrawn: "You withdrew this application and are no longer being considered."
        }
    }
}

extension PublisherApplicationAction {
    var title: String {
        switch self {
        case .startReview: "Mark under review"
        case .shortlist: "Shortlist applicant"
        case .offer: "Offer placement"
        case .reject: "Reject application"
        }
    }

    var successTitle: String {
        switch self {
        case .startReview: "Application under review"
        case .shortlist: "Applicant shortlisted"
        case .offer: "Offer sent"
        case .reject: "Application rejected"
        }
    }
}

extension ApplicationStatus {
    var indicatorColor: Color {
        switch self {
        case .draft, .declined, .withdrawn: .secondary
        case .submitted: .blue
        case .reviewing: UfuqTheme.gold
        case .shortlisted: UfuqTheme.action
        case .offered, .accepted: UfuqTheme.success
        case .rejected: UfuqTheme.destructive
        }
    }

    var publisherTitle: String {
        switch self {
        case .offered: "Offer sent"
        case .rejected: "Rejected"
        case .accepted: "Offer accepted"
        default: applicationTitle
        }
    }
}

/// Both inboxes keep their own status wording and date semantics.
struct ApplicationStatusLine<DateLabel: View>: View {
    let status: ApplicationStatus
    let title: String
    var tint: Color? = nil
    @ViewBuilder let dateLabel: () -> DateLabel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                badge.fixedSize(horizontal: true, vertical: false)
                Spacer()
                dateLabel().fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 5) {
                badge
                dateLabel()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var badge: some View {
        SupervisionStatusBadge(text: title, color: tint ?? status.indicatorColor)
    }
}

extension PlacementOfferOutcome {
    var studentTint: Color {
        switch self {
        case .accepted: UfuqTheme.success
        case .awaitingResponse: UfuqTheme.action
        default: UfuqTheme.secondaryText
        }
    }

    var title: String {
        switch self {
        case .awaitingResponse: "Offer received"
        case .accepted: "Accepted"
        case .declined: "Offer declined"
        case .expired: "Offer expired"
        case .notSelected: "Not selected"
        case .withdrawn: "Application withdrawn"
        }
    }

    var symbol: String {
        switch self {
        case .awaitingResponse: "envelope.open"
        case .accepted: "checkmark.circle.fill"
        case .declined: "envelope.badge"
        case .expired: "clock"
        case .notSelected: "envelope"
        case .withdrawn: "arrow.uturn.backward"
        }
    }

    var explanation: String? {
        switch self {
        case .expired: "The response deadline has passed. You can explore other opportunities when you’re ready."
        case .notSelected: "You weren’t selected for this placement. There are other opportunities to explore."
        case .declined: "You declined this offer. You can explore other opportunities when you’re ready."
        case .withdrawn: "This application has been withdrawn."
        default: nil
        }
    }
}

/// Gentle next step shared by application details and the offer passport.
struct StudentOfferOutcomeNotice: View {
    let outcome: PlacementOfferOutcome
    let canExplore: Bool
    @Environment(AppTabController.self) private var tabs
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let explanation = outcome.explanation {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text(explanation).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if canExplore && outcome != .withdrawn {
                    Button("Explore opportunities", systemImage: "safari") {
                        dismiss()
                        tabs.open(.explore)
                    }
                    .buttonStyle(DirectoryGlassButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
