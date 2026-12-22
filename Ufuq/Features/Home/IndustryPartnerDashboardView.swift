import SwiftUI
import UfuqModels

struct IndustryPartnerDashboardView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var snapshot: Snapshot?
    @State private var error: String?

    private enum Destination: Hashable {
        case posting(String), applicants(String)
    }

    private struct Snapshot {
        let accountID: String
        let listings: [Opportunity]
        let applications: [Application]

        var deadlines: [Opportunity] {
            listings.filter { $0.status == .published && ($0.applicationDeadline ?? .distantPast) > .now }
                .sorted { ($0.applicationDeadline ?? .distantFuture) < ($1.applicationDeadline ?? .distantFuture) }
        }

        var reviewQueue: [(listing: Opportunity, count: Int)] {
            let pending = applications.filter {
                [.submitted, .reviewing, .shortlisted].contains($0.status)
            }
            let counts = Dictionary(grouping: pending, by: \.opportunityID).mapValues(\.count)
            return listings.compactMap { listing in
                counts[listing.id].map { (listing: listing, count: $0) }
            }.sorted { first, second in
                if first.count != second.count { return first.count > second.count }
                return first.listing.title < second.listing.title
            }
        }
    }

    private var current: Snapshot? {
        guard snapshot?.accountID == authentication.account?.id else { return nil }
        return snapshot
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Couldn’t refresh your overview.").font(.subheadline.bold())
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("Try again") { Task { await load() } }.buttonStyle(.bordered)
                    }
                }

                if let current {
                    metrics(current)
                    if let next = current.deadlines.first, let due = next.applicationDeadline {
                        NavigationLink(value: Destination.posting(next.id)) {
                            dashboardRow("Next closing date · \(due.formatted(.dateTime.day().month(.abbreviated)))",
                                         detail: next.title, icon: "calendar", tint: UfuqTheme.action)
                        }.buttonStyle(.plain)
                    }

                    let queue = current.reviewQueue
                    if !queue.isEmpty {
                        LazyVStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                            sectionTitle("Action queue")
                            ForEach(queue, id: \.listing.id) { item in
                                NavigationLink(value: Destination.applicants(item.listing.id)) {
                                    dashboardRow(item.listing.title,
                                                 detail: item.count == 1 ? "1 application to review" : "\(item.count) applications to review",
                                                 icon: "person.2", tint: UfuqTheme.destructive)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                } else if error == nil {
                    loadingSummary
                }

                projectWorkspaces

                if let current {
                    LazyVStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        sectionTitle("Upcoming deadlines")
                        if current.deadlines.isEmpty {
                            Text("No upcoming posting deadlines.").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(current.deadlines.prefix(3)) { listing in
                                if let due = listing.applicationDeadline {
                                    NavigationLink(value: Destination.posting(listing.id)) {
                                        dashboardRow(listing.title,
                                                     detail: "Closes \(due.formatted(.dateTime.day().month(.abbreviated)))",
                                                     icon: "calendar", tint: deadlineTint)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                } else if error == nil {
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        sectionTitle("Upcoming deadlines")
                        dashboardRow("Opportunity name", detail: "Closing date", icon: "calendar", tint: deadlineTint)
                            .redacted(reason: .placeholder)
                            .accessibilityHidden(true)
                    }
                }

                NavigationLink { MeetingsView() } label: {
                    dashboardRow("Meetings", detail: "View meetings and invitations.", icon: "calendar", tint: UfuqTheme.action)
                }
                .buttonStyle(.plain)
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .navigationTitle("Home")
        .navigationDestination(for: Destination.self) { route in
            switch route {
            case .posting(let id):
                if let listing = current?.listings.first(where: { $0.id == id }) {
                    OpportunityDetailView(opportunity: listing, previewOnly: true)
                }
            case .applicants(let id):
                if let listing = current?.listings.first(where: { $0.id == id }) {
                    OpportunityApplicantsView(listing: listing)
                }
            }
        }
        .task(id: authentication.account?.id) {
            snapshot = nil
            await load()
        }
        .refreshable { await load() }
    }

    private var projectWorkspaces: some View {
        NavigationLink { ProjectsView() } label: {
            HStack(spacing: 14) {
                Image(systemName: "folder.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 44, height: 44)
                    .background(UfuqTheme.action.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Project workspaces").font(.headline)
                    Text("Open your placement teams.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 20)
                    .fill(UfuqTheme.surface)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20).fill(UfuqTheme.action.opacity(0.06))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20).strokeBorder(UfuqTheme.action.opacity(0.3))
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader)
    }

    private var metricColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 76), spacing: 8)]
    }

    private var loadingSummary: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: metricColumns, spacing: 8) {
                metric("Live posts", 0, tint: UfuqTheme.ink)
                metric("Applications", 0, tint: deadlineTint)
                metric("New", 0, tint: UfuqTheme.destructive)
                metric("Open offers", 0, tint: UfuqTheme.action)
            }

            dashboardRow("Next closing date", detail: "Opportunity name", icon: "calendar", tint: UfuqTheme.action)
        }
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading placement activity")
    }

    private func metrics(_ snapshot: Snapshot) -> some View {
        LazyVGrid(columns: metricColumns, spacing: 8) {
            NavigationLink { PublishingView() } label: {
                metric("Live posts", snapshot.listings.filter { $0.status == .published }.count, tint: UfuqTheme.ink)
            }
            NavigationLink { ApplicationsView() } label: {
                metric("Applications", snapshot.applications.count, tint: deadlineTint)
            }
            NavigationLink { ApplicationsView() } label: {
                metric("New", snapshot.applications.filter { $0.status == .submitted }.count, tint: UfuqTheme.destructive)
            }
            NavigationLink { ApplicationsView() } label: {
                metric("Open offers", snapshot.applications.filter { $0.status == .offered && $0.offer?.isValid(at: .now) == true }.count, tint: UfuqTheme.action)
            }
        }
        .buttonStyle(.plain)
    }

    private func metric(_ title: String, _ count: Int, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            Text(count.formatted()).font(.title2.bold()).monospacedDigit().foregroundStyle(tint)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
        .accessibilityElement(children: .combine)
    }

    private var deadlineTint: Color {
        scheme == .dark ? UfuqTheme.gold : Color(red: 0.45, green: 0.28, blue: 0.06)
    }

    private func dashboardRow(_ title: String, detail: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        guard authentication.role == .industryPartner, let account = authentication.account else { return }
        error = nil
        let store = PublisherApplicationsViewModel(account: account)
        await store.load()
        guard !Task.isCancelled, authentication.account?.id == account.id,
              authentication.role == .industryPartner else { return }
        if let message = store.errorMessage {
            error = message
            return
        }
        snapshot = Snapshot(accountID: account.id, listings: store.listings, applications: store.applications)
    }
}
