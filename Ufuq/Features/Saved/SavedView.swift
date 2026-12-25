import SwiftUI
import UfuqModels

struct SavedView: View {
    var fromExplore = false
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account {
            SavedContent(account: account, fromExplore: fromExplore).id(account.id)
        } else {
            ContentUnavailableView("Sign in to see saved opportunities", systemImage: "bookmark")
        }
    }
}

private struct SavedContent: View {
    let fromExplore: Bool
    @Environment(AppTabController.self) private var tabs
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var catalogue: LiveApplications
    @State private var savedStore: SavedOpportunitiesStore
    @State private var sort: SortOption = .closingSoon
    @State private var search = ""
    @State private var visibleCount = 10
    @State private var loading = true
    @State private var selectedID: String?

    private enum SortOption: String, CaseIterable {
        case closingSoon = "Closing soon"
        case recentlySaved = "Recently saved"
    }

    init(account: UserAccount, fromExplore: Bool) {
        self.fromExplore = fromExplore
        _catalogue = State(initialValue: LiveApplications(account: account))
        _savedStore = State(initialValue: SavedOpportunitiesStore(userID: account.id))
    }

    private var columns: [GridItem] {
        let count = horizontalSizeClass == .regular && !typeSize.isAccessibilitySize ? 2 : 1
        return Array(repeating: GridItem(.flexible(), spacing: UfuqTheme.contentSpacing, alignment: .top), count: count)
    }

    private var results: [Opportunity] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let ids = savedStore.savedIDs
        let matches = catalogue.opportunities.filter { opportunity in
            ids.contains(opportunity.id) && (query.isEmpty ||
                opportunity.title.localizedStandardContains(query) ||
                opportunity.organizationName.localizedStandardContains(query) ||
                opportunity.location.localizedStandardContains(query) ||
                opportunity.skillClusters.contains { $0.displayName.localizedStandardContains(query) })
        }
        switch sort {
        case .closingSoon:
            return matches.sorted {
                ($0.applicationDeadline ?? .distantFuture) < ($1.applicationDeadline ?? .distantFuture)
            }
        case .recentlySaved:
            let byID = Dictionary(matches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return savedStore.saved.compactMap { byID[$0.opportunityID] }
        }
    }

    private func reload() async {
        guard savedStore.busyIDs.isEmpty else { return }
        async let listings: Void = catalogue.loadDashboardRecords()
        async let bookmarks: Void = savedStore.load()
        _ = await (listings, bookmarks)
        loading = false
    }

    var body: some View {
        let opportunities = results
        WorkspacePage(title: "Saved opportunities") {
            UfuqSearchField(title: "Search saved opportunities", text: $search)
            UfuqFilterBar(label: "Sort saved opportunities", selection: $sort, options: SortOption.allCases,
                          title: { $0.rawValue }, symbol: { $0 == .closingSoon ? "calendar" : "bookmark" })

            if loading {
                UfuqLoadingView("Loading saved opportunities…").frame(maxWidth: .infinity)
            } else if let error = savedStore.errorMessage ?? catalogue.error {
                UfuqGlassCard {
                    Label("Couldn’t update saved opportunities", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry") { Task { await reload() } }
                        .buttonStyle(DirectoryGlassButtonStyle())
                        .disabled(catalogue.busy || savedStore.loading)
                }
            } else if opportunities.isEmpty {
                emptyState
            }

            if !opportunities.isEmpty {
                LazyVGrid(columns: columns, spacing: UfuqTheme.contentSpacing) {
                    ForEach(opportunities.prefix(visibleCount)) { opportunity in
                        card(opportunity)
                    }
                }
                if opportunities.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: opportunities.count, pageSize: 10)
                } else {
                    Text(opportunities.count == 1 ? "1 opportunity" : "\(opportunities.count) opportunities")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if !loading {
                Button("Explore opportunities", systemImage: "safari") {
                    dismiss()
                    if !fromExplore { tabs.open(.explore) }
                }
                .buttonStyle(DirectoryGlassButtonStyle())
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: search) { visibleCount = 10 }
        .onChange(of: sort) { visibleCount = 10 }
        .task { await reload() }
        .refreshable { await reload() }
        .navigationDestination(item: $selectedID) { id in
            if let opportunity = catalogue.opportunities.first(where: { $0.id == id }) {
                OpportunityDetailView(opportunity: opportunity, savedStore: savedStore)
            }
        }
    }

    private var emptyState: some View {
        let searching = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return ContentUnavailableView {
            Label(searching ? "No matching opportunities" : "No saved opportunities",
                  systemImage: searching ? "magnifyingglass" : "bookmark")
        } description: {
            Text(searching ? "Try a title, organisation, location or skill." :
                    "Bookmark an opportunity in Explore to find it here.")
        } actions: {
            if searching { Button("Clear search") { search = "" } }
        }
    }

    private func card(_ opportunity: Opportunity) -> some View {
        UfuqGlassCard {
            Button {
                selectedID = opportunity.id
            } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    OpportunitySummaryRow(opportunity: opportunity)
                    if !opportunity.skillClusters.isEmpty {
                        Text(opportunity.skillClusters.map(\.displayName).joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens opportunity details")
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    if opportunity.status == .closed {
                        SupervisionStatusBadge(text: "Closed", color: .secondary)
                    } else if let date = opportunity.applicationDeadline {
                        Text("\(date <= .now ? "Closed" : "Closes") \(date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline.weight(.medium))
                    } else {
                        Text("No closing date set").font(.subheadline)
                    }
                    if let date = savedStore.savedDate(for: opportunity.id) {
                        Text("Saved \(date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                OpportunityBookmarkButton(opportunity: opportunity, savedStore: savedStore)
                    .disabled(savedStore.loading)
            }
        }
    }
}
