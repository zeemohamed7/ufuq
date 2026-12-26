import SwiftUI
import UfuqModels

/// Filtered inbox backed only by the publisher's own opportunity/application records.
struct PublisherApplicationsView: View {
    @State private var store: PublisherApplicationsViewModel
    @State private var filter: ApplicantFilter = .all
    @State private var opportunityID = ""
    @State private var search = ""
    @State private var visibleCount = 10

    private let listing: Opportunity?

    init(account: UserAccount, listing: Opportunity? = nil, initialFilter: ApplicantFilter = .all) {
        _filter = State(initialValue: initialFilter)
        self.listing = listing
        _store = State(initialValue: PublisherApplicationsViewModel(account: account, listingID: listing?.id))
    }

    private var records: [Application] {
        store.applications.filter { application in
            filter.includes(application) &&
            (opportunityID.isEmpty || application.opportunityID == opportunityID) &&
            (search.isEmpty || application.snapshot?.displayName.localizedCaseInsensitiveContains(search) == true ||
             application.snapshot?.programme.localizedCaseInsensitiveContains(search) == true ||
             store.listings.first(where: { $0.id == application.opportunityID })?.title.localizedCaseInsensitiveContains(search) == true)
        }
    }

    var body: some View {
        let results = records
        WorkspacePage(title: "Applicants") {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                if let listing {
                    Text(store.listings.first?.title ?? listing.title).font(.title2.bold())
                }
                UfuqSearchField(title: listing == nil ? "Search applicants or opportunities" : "Search applicants",
                                text: $search)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        statusFilter
                        if listing == nil { opportunityFilter }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .scrollClipDisabled()
            }

            if store.loading { UfuqLoadingView("Loading applications…") }
            if let error = store.errorMessage {
                UfuqGlassCard {
                    Label("Unable to refresh applicants", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline)
                    Button("Retry") { Task { await store.load() } }.frame(minHeight: 44)
                }
            } else if !store.loading && results.isEmpty {
                ContentUnavailableView {
                    Label(store.applications.isEmpty ? "No applications yet" : "No matching applicants",
                          systemImage: "person.2")
                } description: {
                    Text(store.applications.isEmpty
                        ? "Submitted applications will appear here."
                        : "Try another search or filter.")
                } actions: {
                    if !store.applications.isEmpty {
                        Button("Clear filters") {
                            search = ""
                            opportunityID = ""
                            filter = .all
                        }
                    }
                }
            }
            LazyVStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(results.prefix(visibleCount)) { application in
                    NavigationLink {
                        PublisherApplicationDetailView(store: store, applicationID: application.id)
                    } label: {
                        applicantCard(application)
                    }
                    .buttonStyle(.plain)
                }
                if results.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: results.count, pageSize: 10)
                } else if !results.isEmpty {
                    Text("\(results.count) \(results.count == 1 ? "application" : "applications")")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: filter) { _, _ in visibleCount = 10 }
        .onChange(of: opportunityID) { _, _ in visibleCount = 10 }
        .onChange(of: search) { _, _ in visibleCount = 10 }
        .task { await store.load() }
        .refreshable { await store.load() }
    }

    private var statusFilter: some View {
        Menu {
            Picker("Status", selection: $filter) {
                ForEach(ApplicantFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            UfuqFilterChip(label: "Status", value: filter == .all ? nil : filter.rawValue, fallback: "All statuses")
        }
        .accessibilityLabel("Filter by status")
        .accessibilityValue(filter.rawValue)
    }

    private var opportunityFilter: some View {
        Menu {
            Picker("Opportunity", selection: $opportunityID) {
                Text("All opportunities").tag("")
                ForEach(store.listings) { Text($0.title).tag($0.id) }
            }
        } label: {
            UfuqFilterChip(label: "Opportunity", value: opportunityID.isEmpty ? nil : selectedOpportunity,
                           fallback: "All opportunities")
        }
        .accessibilityLabel("Filter by opportunity")
        .accessibilityValue(selectedOpportunity)
    }

    private var selectedOpportunity: String {
        store.listings.first { $0.id == opportunityID }?.title ?? "All opportunities"
    }

    private func applicantCard(_ application: Application) -> some View {
        let snapshot = application.snapshot
        let initials = snapshot?.displayName.split(whereSeparator: \.isWhitespace)
            .prefix(2).compactMap(\.first).map(String.init).joined().uppercased() ?? ""
        return UfuqGlassCard {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Group {
                    if initials.isEmpty {
                        Image(systemName: "person")
                    } else {
                        Text(initials).font(.subheadline.bold())
                    }
                }
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 40, height: 40)
                .background(UfuqTheme.action.opacity(0.14), in: Circle())
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(snapshot?.displayName ?? "Applicant snapshot unavailable").font(.headline)
                    if listing == nil {
                        Text(store.listings.first { $0.id == application.opportunityID }?.title ?? "Opportunity unavailable")
                            .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText).accessibilityHidden(true)
            }
            if let programme = snapshot?.programme, !programme.isEmpty {
                Text(programme).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    statusBadge(application).fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    submittedDate(application).fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 5) {
                    statusBadge(application)
                    submittedDate(application)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func statusBadge(_ application: Application) -> some View {
        SupervisionStatusBadge(text: application.status.publisherTitle, color: application.status.indicatorColor)
    }

    @ViewBuilder private func submittedDate(_ application: Application) -> some View {
        if let date = application.submittedAt {
            Text(date, format: .dateTime.day().month(.abbreviated).year())
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityLabel("Submitted \(date.formatted(date: .abbreviated, time: .omitted))")
        }
    }
}
