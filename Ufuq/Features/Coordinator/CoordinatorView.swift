import SwiftUI

struct CoordinatorView: View {
    var body: some View {
        WorkspacePage(title: "Coordinator overview") {
            NavigationLink {
                PartnerRegistrationReviewsView()
            } label: {
                WorkspaceRow(title: "Partner registrations", subtitle: "Review organisations requesting access", symbol: "building.2.crop.circle")
            }.buttonStyle(.plain)
        }
    }
}
