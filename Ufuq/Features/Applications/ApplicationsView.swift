import SwiftUI
import UfuqModels

struct ApplicationsView: View {
    @Environment(DemoSession.self) private var session
    @State private var showingDrafts = false

    private var applications: [Application] {
        session.applications.records.filter { showingDrafts ? $0.status == .draft : $0.status != .draft }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        if session.role == .student {
            List {
                Section {
                    Picker("Applications", selection: $showingDrafts) {
                        Text("Active").tag(false)
                        Text("Drafts").tag(true)
                    }.pickerStyle(.segmented)
                    Text("Demo applications are available during this session.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.listRowBackground(UfuqTheme.surface)
                if applications.isEmpty {
                    ContentUnavailableView(showingDrafts ? "No drafts yet" : "No active applications",
                        systemImage: "doc.text", description: Text("Explore an opportunity to start an application."))
                        .listRowBackground(UfuqTheme.surface)
                    NavigationLink("Browse opportunities") { DiscoveryView() }
                }
                ForEach(applications) { application in
                    if let opportunity = SampleData.opportunities.first(where: { $0.id == application.opportunityID }) {
                        NavigationLink {
                            ApplicationDraftView(opportunity: opportunity)
                        } label: {
                            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                                Text(opportunity.title).font(.headline)
                                Text(opportunity.organizationName).foregroundStyle(.secondary)
                                Label(application.status == .draft ? "Continue draft" : "Submitted",
                                      systemImage: application.status == .draft ? "square.and.pencil" : "checkmark.circle")
                                Text(application.updatedAt, style: .date).font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, UfuqTheme.compactSpacing)
                        }.listRowBackground(UfuqTheme.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden).background(UfuqTheme.background)
            .navigationTitle("My applications")
        } else {
            FeaturePlaceholder(title: "Applications", symbol: "doc.text",
                               message: "Applications and review decisions will appear here.")
        }
    }
}
