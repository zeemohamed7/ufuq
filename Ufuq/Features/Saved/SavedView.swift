import SwiftUI
import UfuqModels

/// Student · Saved opportunities (Figma: SavedOpportunities_Light/Dark).
/// Reads the student's saved IDs from Firestore and matches them to published opportunities.
struct SavedView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account {
            SavedContent(account: account).id(account.id)
        } else {
            ContentUnavailableView("Sign in to see saved opportunities", systemImage: "bookmark")
        }
    }
}

private struct SavedContent: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var catalogue: LiveApplications
    @State private var savedStore: SavedOpportunitiesStore
    @State private var sort: SortOption = .closingSoon

    private enum SortOption: String, CaseIterable, Identifiable {
        case closingSoon = "Closing soon"
        case recentlySaved = "Recently saved"
        var id: String { rawValue }
    }

    init(account: UserAccount) {
        _catalogue = State(initialValue: LiveApplications(account: account))
        _savedStore = State(initialValue: SavedOpportunitiesStore(userID: account.id))
    }

    // Adaptive grid: 1 column on iPhone, 2 columns on iPad.
    private var columns: [GridItem] {
        horizontalSizeClass == .regular
            ? [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
            : [GridItem(.flexible())]
    }

    private var savedOpportunities: [Opportunity] {
        let ids = savedStore.savedIDs
        let matches = catalogue.opportunities.filter { ids.contains($0.id) }
        switch sort {
        case .closingSoon:
            return matches.sorted {
                ($0.applicationDeadline ?? .distantFuture) < ($1.applicationDeadline ?? .distantFuture)
            }
<<<<<<< HEAD
            .pickerStyle(.segmented)
            .padding(UfuqTheme.spacing)

            if section == .notifications {
                AlertsView()
            } else if opportunities.isEmpty {
                ContentUnavailableView {
                    Label("No Saved Opportunities", systemImage: "bookmark")
                } description: {
                    Text("Saved opportunities are not connected yet.")
                } actions: {
                    Button("Return to Explore") { dismiss() }
                        .buttonStyle(.bordered)
=======
        case .recentlySaved:
            return matches.sorted {
                (savedStore.savedDate(for: $0.id) ?? .distantPast) > (savedStore.savedDate(for: $1.id) ?? .distantPast)
            }
        }
    }

    private var isLoading: Bool { catalogue.busy || savedStore.loading }
    private var errorText: String? { savedStore.errorMessage ?? catalogue.error }

    private var summaryText: String {
        let count = savedOpportunities.count
        var text = count == 1 ? "1 saved opportunity" : "\(count) saved opportunities"
        if let latest = savedStore.saved.first?.createdAt {
            text += " · Saved \(latest.formatted(.dateTime.day().month(.abbreviated)))"
        }
        return text
    }

    private func reload() async {
        await catalogue.load()
        await savedStore.load()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if isLoading { ProgressView("Loading saved opportunities…") }

                if let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(.secondary)
                    Button("Retry") { Task { await reload() } }
>>>>>>> main
                        .frame(minHeight: 44)
                }

                Text("Saved (\(savedOpportunities.count))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.onAction)
                    .padding(.horizontal, UfuqTheme.contentSpacing)
                    .frame(minHeight: 36)
                    .background(UfuqTheme.action, in: Capsule())

                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Sort by")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Menu {
                        Picker("Sort by", selection: $sort) {
                            ForEach(SortOption.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        HStack {
                            Text(sort.rawValue)
                                .font(.subheadline)
                                .foregroundStyle(UfuqTheme.ink)
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, UfuqTheme.contentSpacing)
                        .frame(minHeight: 48)
                        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                        .overlay {
                            RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                        }
                    }
                    .accessibilityLabel("Sort by")
                    .accessibilityValue(sort.rawValue)
                }

                Text(summaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if savedOpportunities.isEmpty && !isLoading && errorText == nil {
                    ContentUnavailableView {
                        Label("No saved opportunities", systemImage: "bookmark")
                    } description: {
                        Text("Save an opportunity from Explore to find it here.")
                    } actions: {
                        Button("Return to Explore") { dismiss() }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(savedOpportunities) { opportunity in
                            SavedOpportunityCard(opportunity: opportunity, savedStore: savedStore)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Your shortlist")
                        .font(.headline)
                        .foregroundStyle(UfuqTheme.ink)
                    Text("Saving does not submit an application. Open an opportunity and choose Apply when you're ready.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(UfuqTheme.spacing)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(UfuqTheme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: UfuqTheme.radius))

                Button { dismiss() } label: {
                    HStack(spacing: 6) {
                        Text("Explore more opportunities")
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                            .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.bottom, 32)
        }
        .background(UfuqAtmosphereBackground())
        .navigationTitle("Saved opportunities")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
    }
}

private struct SavedOpportunityCard: View {
    let opportunity: Opportunity
    let savedStore: SavedOpportunitiesStore

    private var detailLine: String {
        [opportunity.arrangement.rawValue.capitalized, opportunity.location]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var skillsText: String {
        opportunity.skillClusters.map(\.rawValue).joined(separator: ", ")
    }

    private var closesText: String {
        opportunity.applicationDeadline.map {
            "Closes \($0.formatted(.dateTime.day().month(.abbreviated)))"
        } ?? "No closing date set"
    }

    private var savedText: String? {
        savedStore.savedDate(for: opportunity.id).map {
            "Saved \($0.formatted(.dateTime.day().month(.abbreviated)))"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("OPPORTUNITY")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)
            }

            Text(opportunity.title)
                .font(.title3.bold())
                .foregroundStyle(UfuqTheme.ink)
                .lineLimit(2)

            VStack(alignment: .leading, spacing: 3) {
                Text(opportunity.organizationName)
                Text(detailLine)
                if !skillsText.isEmpty { Text(skillsText) }
                if let savedText { Text(savedText) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack {
                Text(closesText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                NavigationLink {
                    OpportunityDetailView(opportunity: opportunity, savedStore: savedStore)
                } label: {
                    HStack(spacing: 4) {
                        Text("View details")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                    .frame(minHeight: 44)
                }
            }

            Button {
                Task { await savedStore.toggle(opportunity.id) }
            } label: {
                Text("Remove from saved")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.ink)
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(savedStore.busyIDs.contains(opportunity.id))
            .accessibilityLabel("Remove \(opportunity.title) from saved")
        }
        .padding(UfuqTheme.spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
<<<<<<< HEAD
        .background(UfuqTheme.background.ignoresSafeArea())
        .navigationTitle(section == .notifications ? "Notifications" : "Saved / Alerts")
        .navigationBarTitleDisplayMode(.inline)
=======
>>>>>>> main
    }
}
