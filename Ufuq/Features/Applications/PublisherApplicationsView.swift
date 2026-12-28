import SwiftUI
import UfuqModels

/// Filtered inbox backed only by the publisher's own opportunity/application records.
struct PublisherApplicationsView: View {
    @State private var store: PublisherApplicationsViewModel
    @State private var filter: ApplicantFilter = .all
    @State private var opportunityID = ""
    @State private var search = ""
    @State private var visibleCount = 10
    @State private var sort: ApplicantSort = .bestMatch
    @State private var ranker: ApplicantRankingViewModel

    private let listing: Opportunity?

    private enum ApplicantSort: String, CaseIterable {
        case bestMatch = "Best match", newest = "Newest"
    }

    init(account: UserAccount, listing: Opportunity? = nil, initialFilter: ApplicantFilter = .all) {
        _filter = State(initialValue: initialFilter)
        self.listing = listing
        _store = State(initialValue: PublisherApplicationsViewModel(account: account, listingID: listing?.id))
        _ranker = State(initialValue: ApplicantRankingViewModel(uid: account.id))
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

    private struct Presentation {
        var items: [Application]
        var headers: [String: String]
    }

    /// Newest first, or best match. Before the CV step finishes the profile order is shown
    /// without group headings, so rows do not jump while CVs are still being read.
    private func presentation(for results: [Application]) -> Presentation {
        guard sort == .bestMatch else { return Presentation(items: results, headers: [:]) }
        let ranking = ranker.ranking(applications: results, listings: store.listings)
        let byID = Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = ranking.all.compactMap { byID[$0.id] }
        guard ranker.rankingReady else { return Presentation(items: items, headers: [:]) }
        var headers: [String: String] = [:]
        if let first = ranking.ranked.first { headers[first.id] = "Ranked by match" }
        if let first = ranking.notRankedFromCV.first { headers[first.id] = "Not ranked from CV" }
        return Presentation(items: items, headers: headers)
    }

    private var analysisKey: String {
        let applications = store.applications.map {
            "\($0.id)-\($0.updatedAt.timeIntervalSince1970)-\($0.snapshot?.cv?.id ?? "")"
        }.joined(separator: ",")
        let listings = store.listings.map { "\($0.id)-\($0.updatedAt.timeIntervalSince1970)" }
            .joined(separator: ",")
        return "\(sort.rawValue)|\(applications)|\(listings)"
    }

    var body: some View {
        let results = records
        let shown = presentation(for: results)
        WorkspacePage(title: "Applicants") {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                if let listing {
                    Text(store.listings.first?.title ?? listing.title).font(.title2.bold())
                }
                UfuqSearchField(title: listing == nil ? "Search applicants or opportunities" : "Search applicants",
                                text: $search)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        sortMenu
                        statusFilter
                        if listing == nil { opportunityFilter }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .scrollClipDisabled()
            }

            if sort == .bestMatch, !store.applications.isEmpty { rankingStatusLine }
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
                ForEach(shown.items.prefix(visibleCount)) { application in
                    if let heading = shown.headers[application.id] { groupHeader(heading) }
                    NavigationLink {
                        PublisherApplicationDetailView(store: store, applicationID: application.id, ranking: ranker)
                    } label: {
                        applicantCard(application)
                    }
                    .buttonStyle(.plain)
                }
                if results.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: results.count, pageSize: 10)
                } else if !results.isEmpty {
                    Text("\(results.count) \(results.count == 1 ? "application" : "applications")")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: filter) { _, _ in visibleCount = 10 }
        .onChange(of: opportunityID) { _, _ in visibleCount = 10 }
        .onChange(of: search) { _, _ in visibleCount = 10 }
        .onChange(of: sort) { _, _ in visibleCount = 10 }
        .task { await store.load() }
        .task(id: analysisKey) {
            guard sort == .bestMatch, !store.applications.isEmpty else { return }
            await ranker.analyse(applications: store.applications, listings: store.listings)
        }
        .refreshable { await store.load() }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort", selection: $sort) {
                ForEach(ApplicantSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            UfuqFilterChip(label: "Sort", value: sort.rawValue, fallback: "Best match")
        }
        .accessibilityLabel("Sort applicants")
        .accessibilityValue(sort.rawValue)
    }

    @ViewBuilder private var rankingStatusLine: some View {
        switch ranker.status {
        case .idle, .analysing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                if case .analysing(let done, let total) = ranker.status, total > 0 {
                    Text("Reading CVs on this device… \(done) of \(total)")
                } else {
                    Text("Preparing match ranking on this device…")
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
        case .done:
            Label("Ranked using profile skills and CV text. This is decision support: review every application.",
                  systemImage: "sparkles")
                .font(.footnote).foregroundStyle(.secondary)
        case .modelUnavailable:
            Label("Apple Intelligence is not available on this device, so applicants are ordered by profile skills only.",
                  systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func groupHeader(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            if title == "Not ranked from CV" {
                Text("No readable CV text was found, so only profile fit is shown. These applicants are still fully visible.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
        .accessibilityAddTraits(.isHeader)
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
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            if let programme = snapshot?.programme, !programme.isEmpty {
                Text(programme).font(.footnote).foregroundStyle(.secondary)
            }
            if sort == .bestMatch {
                ApplicantMatchBadge(
                    score: ranker.score(for: application, listings: store.listings),
                    analysing: ranker.isAnalysing)
            }
            ApplicationStatusLine(status: application.status, title: application.status.publisherTitle) {
                submittedDate(application)
            }
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func submittedDate(_ application: Application) -> some View {
        if let date = application.submittedAt {
            Text(date, format: .dateTime.day().month(.abbreviated).year())
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel("Submitted \(date.formatted(date: .abbreviated, time: .omitted))")
        }
    }
}
