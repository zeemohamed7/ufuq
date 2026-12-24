import SwiftUI
import UfuqModels

struct IndustryPartnerDashboardView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var snapshot: Snapshot?
    @State private var error: String?
    @State private var queueFilter: QueueFilter = .all

    private enum Destination: Hashable {
        case posting(String), applicants(String)
    }

    private enum QueueFilter: String, CaseIterable {
        case all = "All"
        case review = "Review"
        case followUp = "Follow-up"

        var statuses: [ApplicationStatus] {
            switch self {
            case .all: [.submitted, .reviewing, .shortlisted]
            case .review: [.submitted]
            case .followUp: [.reviewing, .shortlisted]
            }
        }

        var symbol: String {
            switch self {
            case .all: "tray"
            case .review: "doc.text.magnifyingglass"
            case .followUp: "clock.arrow.circlepath"
            }
        }
    }

    private struct Snapshot {
        let accountID: String
        let listings: [Opportunity]
        let applications: [Application]

        var deadlines: [Opportunity] {
            listings.filter { $0.status == .published && ($0.applicationDeadline ?? .distantPast) > .now }
                .sorted { ($0.applicationDeadline ?? .distantFuture) < ($1.applicationDeadline ?? .distantFuture) }
        }

        func reviewQueue(filter: QueueFilter = .all) -> [(listing: Opportunity, count: Int)] {
            let pending = applications.filter { filter.statuses.contains($0.status) }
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
            LazyVStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if let name = authentication.account?.displayName {
                    Text(name)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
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
                                         detail: next.title, icon: "calendar.badge.clock", tint: UfuqTheme.action)
                                .ufuqGlass(tint: UfuqTheme.accent.opacity(0.14), interactive: true)
                        }.buttonStyle(.plain)
                    }

                    if !current.reviewQueue().isEmpty {
                        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                            HStack {
                                Text("Action queue").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                                Spacer()
                                NavigationLink {
                                    ScrollView {
                                        if let snapshot = self.current {
                                            actionQueueContent(snapshot, full: true).padding(UfuqTheme.spacing)
                                        }
                                    }
                                    .background { WorkspaceBackground() }
                                    .navigationTitle("Action queue")
                                    .refreshable { await load() }
                                } label: {
                                    Label("View all", systemImage: "chevron.right")
                                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                                }
                            }
                            actionQueueContent(current, full: false)
                        }
                    }
                } else if error == nil {
                    loadingSummary
                }

                projectWorkspaces

                if let current {
                    if current.deadlines.isEmpty {
                        UfuqManagementList(title: "UPCOMING DEADLINES") {
                            Text("No upcoming posting deadlines.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        }
                    } else {
                        UfuqManagementList(title: "UPCOMING DEADLINES") {
                            ForEach(Array(current.deadlines.prefix(3).enumerated()), id: \.element.id) { index, listing in
                                if let due = listing.applicationDeadline {
                                    NavigationLink(value: Destination.posting(listing.id)) {
                                        deadlineTimelineRow(listing, due: due, first: index == 0,
                                                            last: index == min(current.deadlines.count, 3) - 1)
                                    }
                                }
                            }
                        }
                    }
                } else if error == nil {
                    UfuqManagementList(title: "UPCOMING DEADLINES") {
                        UfuqManagementRow(title: "Opportunity name", symbol: "calendar", color: deadlineTint,
                                          subtitle: "Closing date")
                            .redacted(reason: .placeholder).accessibilityHidden(true)
                    }
                }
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
            queueFilter = .all
            await load()
        }
        .refreshable { await load() }
    }

    private func deadlineTimelineRow(_ listing: Opportunity, due: Date, first: Bool, last: Bool) -> some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            VStack(spacing: 2) {
                Text(due.formatted(.dateTime.day())).font(.title3.bold()).monospacedDigit()
                Text(due.formatted(.dateTime.month(.abbreviated))).font(.caption.weight(.semibold))
            }
            .foregroundStyle(deadlineTint)
            .frame(width: 44)
            .padding(.top, 14)
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                Rectangle().fill(deadlineTint.opacity(0.3)).frame(width: 1, height: 20)
                    .opacity(first ? 0 : 1)
                Circle().fill(deadlineTint).frame(width: 8, height: 8)
                Rectangle().fill(deadlineTint.opacity(0.3)).frame(width: 1)
                    .opacity(last ? 0 : 1)
            }
            .frame(width: 12)
            .accessibilityHidden(true)

            Text(listing.title).font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .padding(.vertical, 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.top, 20).accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(listing.title), applications close \(due.formatted(date: .complete, time: .omitted))")
    }

    private func actionQueueContent(_ snapshot: Snapshot, full: Bool) -> some View {
        let queue = snapshot.reviewQueue(filter: queueFilter)
        return LazyVStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqFilterBar(
                label: "Action queue filter", selection: $queueFilter, options: QueueFilter.allCases,
                title: { filter in
                    let count = snapshot.reviewQueue(filter: filter).reduce(0) { $0 + $1.count }
                    return "\(filter.rawValue) \(count)"
                },
                symbol: { $0.symbol }, usesAccentSelection: true
            )
            if queue.isEmpty {
                Text(queueFilter == .review ? "No new applications to review." : "No applications need follow-up.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.vertical, UfuqTheme.contentSpacing)
            }
            ForEach(full ? queue : Array(queue.prefix(3)), id: \.listing.id) { item in
                UfuqGlassCard {
                    HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.listing.title).font(.subheadline.weight(.semibold))
                            Text(item.listing.organizationName).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Text("\(item.count)")
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(UfuqTheme.action)
                    }
                    Text(queueFilter == .followUp
                         ? "\(item.count) \(item.count == 1 ? "application" : "applications") to follow up"
                         : "\(item.count) \(item.count == 1 ? "application" : "applications") to review")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    NavigationLink(value: Destination.applicants(item.listing.id)) {
                        HStack {
                            Text(queueFilter == .followUp ? "View applicants" : "Review applications")
                            Spacer()
                            Image(systemName: "arrow.right").accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var projectWorkspaces: some View {
        UfuqManagementList(title: "PROJECT MANAGEMENT") {
            NavigationLink { ProjectsView() } label: {
                UfuqManagementRow(title: "Project workspaces", symbol: "folder", color: UfuqTheme.action)
            }
            UfuqManagementDivider()
            NavigationLink { MeetingsView() } label: {
                UfuqManagementRow(title: "Meetings", symbol: "calendar", color: .blue)
            }
        }
    }

    private var loadingSummary: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            UfuqDashboardKPIGrid {
                metric("Live posts", 0, symbol: "list.bullet.rectangle", tint: UfuqTheme.ink)
                metric("Applications", 0, symbol: "person.2", tint: deadlineTint)
                metric("New", 0, symbol: "person.badge.plus", tint: UfuqTheme.destructive)
                metric("Open offers", 0, symbol: "envelope.open", tint: UfuqTheme.action)
            }

            dashboardRow("Next closing date", detail: "Opportunity name", icon: "calendar.badge.clock", tint: UfuqTheme.action)
                .ufuqGlass(tint: UfuqTheme.accent.opacity(0.14))
        }
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading placement activity")
    }

    private func metrics(_ snapshot: Snapshot) -> some View {
        UfuqDashboardKPIGrid {
            NavigationLink { PublishingView() } label: {
                metric("Live posts", snapshot.listings.filter { $0.status == .published }.count, symbol: "list.bullet.rectangle", tint: UfuqTheme.ink)
            }
            NavigationLink { ApplicationsView() } label: {
                metric("Applications", snapshot.applications.count, symbol: "person.2", tint: deadlineTint)
            }
            NavigationLink { ApplicationsView() } label: {
                metric("New", snapshot.applications.filter { $0.status == .submitted }.count, symbol: "person.badge.plus", tint: UfuqTheme.destructive)
            }
            NavigationLink { ApplicationsView() } label: {
                metric("Open offers", snapshot.applications.filter { $0.status == .offered && $0.offer?.isValid(at: .now) == true }.count, symbol: "envelope.open", tint: UfuqTheme.action)
            }
        }
        .buttonStyle(.plain)
    }

    private func metric(_ title: String, _ count: Int, symbol: String, tint: Color) -> some View {
        UfuqDashboardKPICard(title: title, symbol: symbol, value: count.formatted(), color: tint)
    }

    private var deadlineTint: Color {
        scheme == .dark ? UfuqTheme.gold : Color(red: 0.45, green: 0.28, blue: 0.06)
    }

    private func dashboardRow(_ title: String, detail: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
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
