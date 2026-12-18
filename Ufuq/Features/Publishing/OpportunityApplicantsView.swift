import SwiftUI
import UfuqModels

struct OpportunityApplicantsView: View {
    let listing: Opportunity
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account, account.id == listing.publisherID,
           authentication.role == .supervisor || authentication.role == .industryPartner {
            PublisherApplicationsView(account: account, listing: listing)
                .id(account.id + ":" + listing.id)
                .toolbar(.visible, for: .tabBar)
        } else {
            ContentUnavailableView("Applicants unavailable", systemImage: "lock",
                description: Text("Only the publisher can review these applications."))
        }
    }
}
