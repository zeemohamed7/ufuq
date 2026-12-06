import SwiftUI
import UfuqModels

struct SavedView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var section: Section

    enum Section: String, CaseIterable {
        case saved = "Saved", notifications = "Notifications"
    }

    init(initialSection: Section = .saved) {
        _section = State(initialValue: initialSection)
    }

    // Keep the incoming layout without resurrecting the removed in-memory demo session.
    private let opportunities: [Opportunity] = []

    var body: some View {
        VStack(spacing: 0) {
            Picker("Saved and notifications", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(UfuqTheme.spacing)

            if section == .notifications {
                NotificationsContentView()
            } else if opportunities.isEmpty {
                ContentUnavailableView {
                    Label("No saved opportunities", systemImage: "bookmark")
                } description: {
                    Text("Saved opportunities are not connected yet.")
                } actions: {
                    Button("Return to Explore") { dismiss() }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                }
            } else {
                List(opportunities) { opportunity in
                    NavigationLink { OpportunityDetailView(opportunity: opportunity) } label: {
                        OpportunityRow(opportunity: opportunity)
                    }.listRowBackground(UfuqTheme.surface)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(UfuqTheme.background.ignoresSafeArea())
        .navigationTitle(section == .notifications ? "Notifications" : "Saved / alerts")
        .navigationBarTitleDisplayMode(.inline)
    }
}
