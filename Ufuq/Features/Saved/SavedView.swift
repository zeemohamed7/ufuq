import SwiftUI

struct SavedView: View {
    @Environment(DemoSession.self) private var session
    var body: some View {
        List {
            ForEach(SampleData.opportunities.filter { session.savedOpportunityIDs.contains($0.id) }) { opportunity in
                NavigationLink(opportunity.title) { OpportunityDetailView(opportunity: opportunity) }
            }
        }
        .overlay {
            if session.savedOpportunityIDs.isEmpty {
                ContentUnavailableView("Your shortlist starts here", systemImage: "bookmark", description: Text("Save opportunities from Explore to see them here."))
            }
        }
        .scrollContentBackground(.hidden).background(UfuqTheme.background).navigationTitle("Saved")
    }
}
