import SwiftUI

struct SavedView: View {
    @Environment(DemoSession.self) private var session
    @State private var section: Section = .saved
    private enum Section: String, CaseIterable {
        case saved = "Saved", notifications = "Notifications"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Saved and notifications", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding()

            if section == .notifications {
                ContentUnavailableView("Notifications", systemImage: "bell",
                    description: Text("Deadline reminders, status changes and feedback will appear here."))
            } else {
                List {
                    ForEach(SampleData.opportunities.filter { session.savedOpportunityIDs.contains($0.id) }) { opportunity in
                        NavigationLink(opportunity.title) { OpportunityDetailView(opportunity: opportunity) }
                    }
                }
                .overlay {
                    if session.savedOpportunityIDs.isEmpty {
                        ContentUnavailableView("Your shortlist starts here", systemImage: "bookmark",
                            description: Text("Save opportunities from Explore to see them here."))
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(UfuqTheme.background)
        .navigationTitle("Saved / alerts")
    }
}
