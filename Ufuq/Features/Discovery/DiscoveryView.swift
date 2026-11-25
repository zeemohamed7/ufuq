import SwiftUI
import UfuqModels

struct DiscoveryView: View {
    @State private var search = ""
    private var results: [Opportunity] {
        SampleData.opportunities.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.organizationName.localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        List(results) { opportunity in
            NavigationLink { OpportunityDetailView(opportunity: opportunity) } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text(opportunity.title).font(.headline)
                    Text(opportunity.organizationName).foregroundStyle(.secondary)
                    Label(opportunity.location, systemImage: "mappin.and.ellipse").font(.caption)
                }.padding(.vertical, UfuqTheme.compactSpacing)
            }.listRowBackground(UfuqTheme.surface)
        }
        .overlay { if results.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, prompt: "Search opportunities")
        .scrollContentBackground(.hidden).background(UfuqTheme.background)
        .navigationTitle("Explore")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { SavedView() } label: {
                    Label("Saved opportunities", systemImage: "bookmark")
                }
            }
        }
    }
}

struct OpportunityDetailView: View {
    @Environment(DemoSession.self) private var session
    let opportunity: Opportunity
    private var applicationAction: String {
        guard let application = session.applications.application(for: opportunity.id) else { return "Apply" }
        return application.status == .draft ? "Continue draft" : "View application"
    }
    private var isSaved: Bool { session.savedOpportunityIDs.contains(opportunity.id) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text("Demo opportunity").font(.subheadline).foregroundStyle(.secondary)
                Text(opportunity.title).font(.largeTitle.bold())
                Text(opportunity.organizationName).foregroundStyle(.secondary)
                UfuqCard {
                    Label(opportunity.location, systemImage: "mappin.and.ellipse")
                    Text(opportunity.description)
                    Text("Eligibility").font(.headline)
                    Text(opportunity.eligibility)
                }
                Button {
                    if isSaved { session.savedOpportunityIDs.remove(opportunity.id) }
                    else { session.savedOpportunityIDs.insert(opportunity.id) }
                } label: {
                    Label(isSaved ? "Remove from saved" : "Save opportunity", systemImage: isSaved ? "bookmark.fill" : "bookmark")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.bordered)
                .accessibilityValue(isSaved ? "Saved" : "Not saved")
                if session.role == .student {
                    NavigationLink {
                        ApplicationDraftView(opportunity: opportunity)
                    } label: {
                        Text(applicationAction)
                    }.buttonStyle(UfuqPrimaryButtonStyle())
                    NavigationLink("My applications") { ApplicationsView() }
                }
            }.padding(UfuqTheme.spacing)
        }.background(UfuqTheme.background).navigationTitle("Opportunity").navigationBarTitleDisplayMode(.inline)
    }
}
