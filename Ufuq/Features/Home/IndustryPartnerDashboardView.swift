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

    @ViewBuilder private func partnerGreeting(_ greeting: String) -> some View {
        if let item = current?.approvals.first {
            let prompt = item.review.kind == .proposalApproval
                ? "Your team is waiting for you to review the proposal for \(item.project.title)."
                : "\(item.project.title) is ready for your final sign-off."
            NavigationLink {
                PartnerProjectReviewView(item: item.review, studentName: item.studentName)
                    .onDisappear { Task { await load() } }
            } label: {
                CrewGreeting(role: nil, greeting: greeting, count: nil, prompt: prompt)
            }
            .buttonStyle(.plain)
        } else if let current, let pending = oldestPendingApplicant(in: current) {
            let review = pending.application.status == .submitted
            let prompt = review ? "You have an application to review for \(pending.listing.title)."
                : "Let’s follow up with applicants for \(pending.listing.title)."
            NavigationLink(value: Destination.applicants(pending.listing.id, review ? .toReview : .followUp)) {
                CrewGreeting(role: nil, greeting: greeting, count: nil, prompt: prompt)
            }
            .buttonStyle(.plain)
        } else {
            CrewGreeting(role: nil, greeting: greeting, count: current == nil ? nil : 0, prompt: nil,
                         incomplete: error != nil || approvalError)
        }
    }

    private func oldestPendingApplicant(in snapshot: Snapshot) -> (application: Application, listing: Opportunity)? {
        let listings = Dictionary(grouping: snapshot.listings, by: \.id)
        let pending = snapshot.applications.filter {
            ApplicantFilter.pendingAction.includes($0) && listings[$0.opportunityID] != nil
        }
        guard let application = pending.min(by: {
            ($0.submittedAt ?? $0.createdAt) < ($1.submittedAt ?? $1.createdAt)
        }), let listing = listings[application.opportunityID]?.first else { return nil }
        return (application, listing)
    }

    var body: some View {
        DashboardPage(loading: current == nil && error == nil, header: partnerGreeting) {
            LazyVStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if let error {
                    UfuqFeedback(kind: .error, message: "Couldn’t refresh your overview. \(error)") {
                        Task { await load() }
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
                        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                            Text("UPCOMING DEADLINES").font(.caption.bold()).foregroundStyle(.secondary)
                            ForEach(Array(current.deadlines.prefix(3))) { listing in
                                if let due = listing.applicationDeadline {
                                    NavigationLink(value: Destination.posting(listing.id)) {
                                        UfuqGlassCard { deadlineRow(listing, due: due) }
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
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

    private func deadlineRow(_ listing: Opportunity, due: Date) -> some View {
        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            VStack(spacing: 2) {
                Text(due.formatted(.dateTime.day())).font(.title3.bold()).monospacedDigit()
                Text(due.formatted(.dateTime.month(.abbreviated))).font(.caption.weight(.semibold))
            }
            .foregroundStyle(deadlineTint)
            .frame(width: 44)
            .accessibilityHidden(true)

            Text(listing.title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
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
                UfuqEmptyActionQueue(title: queueFilter == .all ? "All systems clear" : "Nothing in this category", message: queueFilter == .all
                    ? "No applications or project approvals need your attention."
                    : "There are no items in this category.")
            } else if !queue.isEmpty {
                ForEach(items, id: \.id) { item in
                    switch item {
                    case .applicants(let listing, let count): queueRow(listing, count: count)
                    case .approval(let approval): approvalRow(approval)
                    }
                }
            }
        }
    }

    private func approvalRow(_ item: PartnerProjectApprovalService.QueueItem) -> some View {
        NavigationLink {
            PartnerProjectReviewView(item: item.review, studentName: item.studentName)
                .onDisappear { Task { await load() } }
        } label: {
            UfuqActionQueueCard(
                symbol: item.review.kind == .proposalApproval ? "doc.text.magnifyingglass" : "checkmark.seal",
                tint: UfuqTheme.action, status: item.review.title, title: item.project.title,
                subtitle: item.studentName)
        }
        .buttonStyle(.plain)
    }

    private func queueRow(_ listing: Opportunity, count: Int) -> some View {
        let tint = queueFilter == .followUp ? deadlineTint : UfuqTheme.action
        let action = switch queueFilter {
        case .all: "View applicants"
        case .review: "Review applications"
        case .followUp: "Follow up"
        }
        return NavigationLink(value: Destination.applicants(listing.id, queueFilter.applicantFilter)) {
            UfuqActionQueueCard(symbol: queueFilter.symbol, tint: tint,
                                status: "\(count) \(count == 1 ? "application" : "applications")",
                                title: listing.title)
        }
        .buttonStyle(.plain)
        .accessibilityHint(action)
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
