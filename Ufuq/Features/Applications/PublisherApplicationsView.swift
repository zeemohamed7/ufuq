import SwiftUI
import UfuqModels

private enum ApplicantFilter: String, CaseIterable {
    case all = "All", toReview = "To review", reviewing = "Under review"
    case shortlisted = "Shortlisted", offered = "Offers", history = "History"

    func includes(_ status: ApplicationStatus) -> Bool {
        switch self {
        case .all: status != .draft
        case .toReview: status == .submitted
        case .reviewing: status == .reviewing
        case .shortlisted: status == .shortlisted
        case .offered: status == .offered
        case .history: status.section == .history
        }
    }
}

/// Filtered inbox backed only by the publisher's own opportunity/application records.
struct PublisherApplicationsView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var store: PublisherApplicationsViewModel
    @State private var filter: ApplicantFilter = .all
    @State private var opportunityID = ""
    @State private var search = ""

    init(account: UserAccount) {
        _store = State(initialValue: PublisherApplicationsViewModel(account: account))
    }

    private var records: [Application] {
        store.applications.filter { application in
            filter.includes(application.status) &&
            (opportunityID.isEmpty || application.opportunityID == opportunityID) &&
            (search.isEmpty || application.snapshot?.displayName.localizedCaseInsensitiveContains(search) == true ||
             application.snapshot?.programme.localizedCaseInsensitiveContains(search) == true ||
             store.listings.first(where: { $0.id == application.opportunityID })?.title.localizedCaseInsensitiveContains(search) == true)
        }
    }

    var body: some View {
        WorkspacePage(title: "Applicants") {
            VStack(alignment: .leading, spacing: 12) {
                // Stack controls at accessibility sizes so selected values stay readable.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout { statusFilter; opportunityFilter }
                HStack {
                    Text("\(records.count) \(records.count == 1 ? "application" : "applications")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    if filter != .all || !opportunityID.isEmpty || !search.isEmpty {
                        Button("Reset") { filter = .all; opportunityID = ""; search = "" }
                            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                            .accessibilityLabel("Reset applicant filters and search")
                    }
                }
            }
            if store.loading { ProgressView("Loading applications…") }
            if let error = store.errorMessage {
                UfuqCard {
                    Label("Unable to Refresh Applicants", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline)
                    Button("Retry") { Task { await store.load() } }.frame(minHeight: 44)
                }
            } else if !store.loading && records.isEmpty {
                ContentUnavailableView("No Applications to Show", systemImage: "doc.text",
                    description: Text(store.applications.isEmpty
                        ? "Submitted applications for your opportunities will appear here."
                        : "Try another status, opportunity or search."))
            }
            ForEach(records) { application in
                NavigationLink {
                    PublisherApplicationDetailView(store: store, applicationID: application.id)
                } label: {
                    UfuqCard {
                        Text(application.snapshot?.displayName ?? "Applicant snapshot unavailable").font(.headline)
                        Text(store.listings.first(where: { $0.id == application.opportunityID })?.title ?? "Opportunity unavailable")
                            .font(.subheadline)
                        Text(application.snapshot?.programme ?? "").font(.subheadline).foregroundStyle(.secondary)
                        HStack {
                            HStack(spacing: UfuqTheme.compactSpacing) {
                                Circle().fill(application.status.indicatorColor)
                                    .frame(width: 8, height: 8).accessibilityHidden(true)
                                Text(application.status.publisherTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UfuqTheme.ink)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").accessibilityHidden(true)
                        }
                        if let date = application.submittedAt {
                            Text("Submitted \(date.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
        .searchable(text: $search, prompt: "Search applicants or opportunities")
        .task { await store.load() }
        .refreshable { await store.load() }
    }

    private var statusFilter: some View {
        Menu {
            Picker("Status", selection: $filter) {
                ForEach(ApplicantFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            filterLabel("Status", value: filter.rawValue)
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
            filterLabel("Opportunity", value: selectedOpportunity)
        }
        .accessibilityLabel("Filter by opportunity")
        .accessibilityValue(selectedOpportunity)
    }

    private var selectedOpportunity: String {
        store.listings.first { $0.id == opportunityID }?.title ?? "All opportunities"
    }

    private func filterLabel(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value).font(.subheadline.weight(.medium))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action).accessibilityHidden(true)
            }
        }
        .foregroundStyle(UfuqTheme.ink)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(12)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
        .overlay { RoundedRectangle(cornerRadius: UfuqTheme.controlRadius).strokeBorder(UfuqTheme.border) }
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
    }
}
