import SwiftUI
import UfuqModels

struct OpportunityApplicantsView: View {
    let listing: Opportunity
    var initialFilter: ApplicantFilter = .all
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account, listing.canManagePosting(account.id),
           authentication.role == .industryPartner {
            PublisherApplicationsView(account: account, listing: listing, initialFilter: initialFilter)
                .id(account.id + ":" + listing.id)
                .toolbar(.visible, for: .tabBar)
        } else {
            ContentUnavailableView("Applicants unavailable", systemImage: "lock",
                description: Text("Only authorised posting contacts can review these applications."))
        }
    }
}
