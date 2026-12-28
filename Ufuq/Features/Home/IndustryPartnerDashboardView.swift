import SwiftUI
import UfuqModels

struct IndustryPartnerDashboardView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var snapshot: Snapshot?
    @State private var error: String?
    @State private var meetingCount: Int?
    @State private var meetingError = false
    @State private var approvalError = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var refreshID = UUID()
    @State private var queueFilter: QueueFilter = .all

    private enum Destination: Hashable {
        case posting(String), applicants(String, ApplicantFilter)
    }

    private enum QueueFilter: String, CaseIterable {
        case all = "All"
        case review = "Review"
        case followUp = "Follow-up"

        var applicantFilter: ApplicantFilter {
            switch self {
            case .all: .pendingAction
            case .review: .toReview
            case .followUp: .followUp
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

    private enum QueueEntry: Identifiable {
        case applicants(Opportunity, Int)
        case approval(PartnerProjectApprovalService.QueueItem)

        var id: String {
            switch self {
            case .applicants(let listing, _): "applicants/" + listing.id
            case .approval(let item): "approval/" + item.id
            }
        }
    }

    private struct Snapshot {
        let accountID: String
        let listings: [Opportunity]
        let applications: [Application]
        let approvals: [PartnerProjectApprovalService.QueueItem]

        func pendingApprovals(_ filter: QueueFilter) -> [PartnerProjectApprovalService.QueueItem] {
            approvals.filter {
                switch filter {
                case .all: true
                case .review: $0.review.kind == .proposalApproval
                case .followUp: $0.review.kind == .finalSignOff
                }
            }
        }

        var deadlines: [Opportunity] {
            listings.filter { $0.status == .published && ($0.applicationDeadline ?? .distantPast) > .now }
                .sorted { ($0.applicationDeadline ?? .distantFuture) < ($1.applicationDeadline ?? .distantFuture) }
        }

        func count(_ filter: ApplicantFilter) -> Int {
            let now = Date()
            return applications.filter { filter.includes($0, at: now) }.count
        }

        func reviewQueue(filter: QueueFilter) -> [(listing: Opportunity, count: Int)] {
            let pending = applications.filter { filter.applicantFilter.includes($0) }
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
                if let error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Couldn’t refresh your overview.").font(.subheadline.bold())
                        Text(error).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        Button("Try again") { Task { await load() } }.buttonStyle(.bordered)
                    }
                }

                if let current {
                    metrics(current)
                    VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                        UfuqActionQueueHeader {
                            ScrollView {
                                if let current = self.current {
                                    actionQueueContent(current, full: true)
                                        .padding(UfuqTheme.spacing)
                                        .foregroundStyle(UfuqTheme.ink)
                                }
                            }
                            .background { WorkspaceBackground().ignoresSafeArea() }
                            .workspaceScreenTitle("Action queue", presentation: .pushed)
                            .refreshable { await load() }
                        }
                        actionQueueContent(current, full: false)
                    }
                } else if error == nil {
                    metrics(nil).redacted(reason: .placeholder).disabled(true).accessibilityHidden(true)
                }

                management

                if let current {
                    if current.deadlines.isEmpty {
                        UfuqManagementList(title: "UPCOMING DEADLINES") {
                            Text("No upcoming posting deadlines.")
                                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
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
        .background { WorkspaceBackground().ignoresSafeArea() }
        .foregroundStyle(UfuqTheme.ink)
        .workspaceScreenTitle("Home", presentation: .root)
        .navigationDestination(for: Destination.self) { route in
            switch route {
            case .posting(let id):
                if let listing = current?.listings.first(where: { $0.id == id }) {
                    OpportunityDetailView(opportunity: listing, previewOnly: true)
                }
            case .applicants(let id, let filter):
                if let listing = current?.listings.first(where: { $0.id == id }) {
                    OpportunityApplicantsView(listing: listing, initialFilter: filter)
                }
            }
        }
        .task(id: authentication.account?.id) {
            if snapshot?.accountID != authentication.account?.id {
                snapshot = nil
                queueFilter = .all
                meetingCount = nil
            }
            await load()
        }
        .refreshable { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
    }

    private func deadlineTimelineRow(_ listing: Opportunity, due: Date, first: Bool, last: Bool) -> some View {
        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            VStack(spacing: 2) {
                Text(due.formatted(.dateTime.day())).font(.title3.bold()).monospacedDigit()
                Text(due.formatted(.dateTime.month(.abbreviated))).font(.caption.weight(.semibold))
            }
            .foregroundStyle(deadlineTint)
            .frame(width: 44)
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                Rectangle().fill(deadlineTint.opacity(0.3)).frame(width: 1)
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
                .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(listing.title), applications close \(due.formatted(date: .complete, time: .omitted))")
    }

    private func actionQueueContent(_ snapshot: Snapshot, full: Bool) -> some View {
        let queue: [QueueEntry] = snapshot.pendingApprovals(queueFilter).map { .approval($0) } +
            snapshot.reviewQueue(filter: queueFilter).map { .applicants($0.listing, $0.count) }
        let items = full ? queue : Array(queue.prefix(3))
        return VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqFilterBar(
                label: "Action queue filter", selection: $queueFilter, options: QueueFilter.allCases,
                title: { "\($0.rawValue) \(snapshot.count($0.applicantFilter) + snapshot.pendingApprovals($0).count)" },
                symbol: { $0.symbol }
            )
            if approvalError {
                UfuqGlassCard {
                    Label("Partner approvals couldn’t be refreshed", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(DirectoryGlassButtonStyle())
                }
            }
            if queue.isEmpty && !approvalError {
                UfuqEmptyActionQueue(message: queueFilter == .all
                    ? "No applications or project approvals need your attention."
                    : "There are no items in this category.")
            } else if !queue.isEmpty {
                UfuqGlassCard {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider() }
                        switch item {
                        case .applicants(let listing, let count): queueRow(listing, count: count)
                        case .approval(let approval): approvalRow(approval)
                        }
                    }
                }
            }
        }
    }

    private func approvalRow(_ item: PartnerProjectApprovalService.QueueItem) -> some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: item.review.kind == .proposalApproval ? "doc.text.magnifyingglass" : "checkmark.seal")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 40, height: 40)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text(item.review.title).font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                Text(item.project.title).font(.headline)
                Text(item.studentName).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                NavigationLink {
                    PartnerProjectReviewView(item: item.review, studentName: item.studentName)
                        .onDisappear { Task { await load() } }
                } label: {
                    Text(item.review.kind == .proposalApproval ? "Review proposal" : "Review final sign-off")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
                .accessibilityLabel("\(item.review.title) for \(item.studentName), \(item.project.title)")
            }
        }
    }

    private func queueRow(_ listing: Opportunity, count: Int) -> some View {
        let tint = queueFilter == .followUp ? deadlineTint : UfuqTheme.action
        let action = switch queueFilter {
        case .all: "View applicants"
        case .review: "Review applications"
        case .followUp: "Follow up"
        }
        return HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: queueFilter.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("\(count) \(count == 1 ? "application" : "applications")")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                Text(listing.title).font(.headline)
                NavigationLink(value: Destination.applicants(listing.id, queueFilter.applicantFilter)) {
                    Text(action).frame(maxWidth: .infinity)
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
                .accessibilityLabel("\(action) for \(listing.title)")
            }
        }
    }

    @ViewBuilder private func applicants(_ filter: ApplicantFilter) -> some View {
        if let account = authentication.account, authentication.role == .industryPartner {
            PublisherApplicationsView(account: account, initialFilter: filter).id(account.id)
        }
    }

    @ViewBuilder private var management: some View {
        UfuqManagementList(title: "FOLLOW-UP") {
            NavigationLink { MeetingsView() } label: {
                UfuqManagementRow(title: "Meetings", symbol: "calendar", color: UfuqTheme.action, count: meetingCount)
            }
            UfuqManagementDivider()
            NavigationLink { applicants(.openOffers) } label: {
                UfuqManagementRow(title: "Open offers", symbol: "envelope.open", color: UfuqTheme.success,
                                  count: current?.count(.openOffers))
            }
        }
        if meetingError {
            HStack {
                Text("Meeting count unavailable.").font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                Spacer()
                Button("Retry") { Task { await load() } }
            }
        }
        UfuqManagementList(title: "MANAGEMENT") {
            NavigationLink { applicants(.all) } label: {
                UfuqManagementRow(title: "Applicants", symbol: "person.2", color: .blue)
            }
            UfuqManagementDivider()
            ProjectWorkspacesLink()
            UfuqManagementDivider()
            NavigationLink { PublishingView() } label: {
                UfuqManagementRow(title: "Postings", symbol: "list.bullet.rectangle", color: .indigo)
            }
        }
    }

    private func metrics(_ snapshot: Snapshot?) -> some View {
        UfuqDashboardKPIGrid {
            NavigationLink { PublishingView(initialFilter: .published) } label: {
                metric("Live postings", snapshot?.listings.filter { $0.status == .published }.count ?? 0,
                       symbol: "list.bullet.rectangle", tint: UfuqTheme.action)
            }
            NavigationLink { applicants(.all) } label: {
                metric("Applications", snapshot?.count(.all) ?? 0, symbol: "person.2", tint: .blue)
            }
            NavigationLink { applicants(.toReview) } label: {
                metric("To review", snapshot?.count(.toReview) ?? 0, symbol: "doc.text.magnifyingglass", tint: deadlineTint)
            }
            NavigationLink { applicants(.openOffers) } label: {
                metric("Open offers", snapshot?.count(.openOffers) ?? 0, symbol: "envelope.open", tint: UfuqTheme.success)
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

    private func load() async {
        guard authentication.role == .industryPartner, let account = authentication.account else { return }
        let request = UUID()
        refreshID = request
        error = nil
        meetingError = false
        approvalError = false
        async let pendingApprovals: [PartnerProjectApprovalService.QueueItem]? = try? PartnerProjectApprovalService.pendingActions(uid: account.id)
        async let meetings: Int? = try? FirebaseMeetingService().dashboardCounts(uid: account.id, role: .industryPartner).awaitingResponse
        let store = PublisherApplicationsViewModel(account: account)
        await store.load()
        guard !Task.isCancelled, request == refreshID, authentication.account?.id == account.id,
              authentication.role == .industryPartner else { return }
        let approvals = await pendingApprovals
        guard !Task.isCancelled, request == refreshID, authentication.account?.id == account.id,
              authentication.role == .industryPartner else { return }
        approvalError = approvals == nil
        if let message = store.errorMessage {
            error = message
        } else {
            snapshot = Snapshot(accountID: account.id, listings: store.listings, applications: store.applications,
                                approvals: approvals ?? [])
        }
        let count = await meetings
        guard !Task.isCancelled, request == refreshID, authentication.account?.id == account.id,
              authentication.role == .industryPartner else { return }
        meetingCount = count
        meetingError = count == nil
    }
}
