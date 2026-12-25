import SwiftUI
import UfuqModels

struct MyApplicationsView: View {
    @Bindable var store: LiveApplications
    @State private var selectedApplicationID: String?
    @State private var section: ApplicationSection = .active
    @State private var showingWithdrawalSuccess = false

    @State private var search = ""
    @State private var visibleCount = 10

    var body: some View {
        let listings = Dictionary(store.opportunities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = store.applications.filter { application in
            guard !query.isEmpty else { return true }
            guard let listing = listings[application.opportunityID] else { return false }
            return listing.title.localizedStandardContains(query) ||
                listing.organizationName.localizedStandardContains(query)
        }
        let records = matches.filter { $0.status.section == section }.sorted { $0.updatedAt > $1.updatedAt }
        WorkspacePage(title: "My applications") {
            UfuqSearchField(title: "Search title or organisation", text: $search)
            UfuqFilterBar(
                label: "Application section", selection: $section, options: ApplicationSection.allCases,
                title: { section in
                    guard !store.busy, store.error == nil else { return section.title }
                    let count = matches.filter { $0.status.section == section }.count
                    return "\(section.title) \(count)"
                }, symbol: { section in
                    switch section {
                    case .active: "paperplane"
                    case .drafts: "square.and.pencil"
                    case .history: "clock"
                    }
                }
            )

            if store.busy {
                UfuqLoadingView("Loading applications…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, UfuqTheme.spacing)
            }
            if let error = store.error {
                UfuqGlassCard {
                    Label("Unable to Load Applications", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry") { Task { await store.load() } }
                        .buttonStyle(DirectoryGlassButtonStyle())
                }
            } else if !store.busy && records.isEmpty {
                ContentUnavailableView {
                    Label(query.isEmpty ? emptyTitle : "No matching applications",
                          systemImage: query.isEmpty ? emptySymbol : "magnifyingglass")
                } description: {
                    Text(query.isEmpty ? emptyMessage : "Try a different search or section.")
                } actions: {
                    if !query.isEmpty { Button("Clear search") { search = "" } }
                }
            }
            LazyVStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(records.prefix(visibleCount)) { application in
                    applicationCard(application, opportunity: listings[application.opportunityID])
                }
                if records.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: records.count, pageSize: 10)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: section) { visibleCount = 10 }
        .onChange(of: search) { visibleCount = 10 }
        // Keep the destination alive when acceptance moves the row to History.
        .navigationDestination(item: $selectedApplicationID) { id in
            ApplicationStatusView(store: store, applicationID: id)
        }
        .refreshable { await store.load() }
        .alert("Application withdrawn", isPresented: $showingWithdrawalSuccess) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("You can find this application in History.")
        }
    }

    private func applicationCard(_ application: Application, opportunity: Opportunity?) -> some View {
        let draft = application.status == .draft
        let coverURL = opportunity?.coverImage.flatMap { $0.secureURL.scheme == "https" ? $0.secureURL : nil }
        return UfuqGlassCard {
            Button {
                selectedApplicationID = application.id
            } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        ApplicationOpportunityThumbnail(url: coverURL)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(opportunity?.title ?? "Opportunity unavailable").font(.headline)
                            if let opportunity {
                                Text(opportunity.organizationName).font(.subheadline)
                                let meta = [opportunity.arrangement.rawValue.capitalized, opportunity.location]
                                    .filter { !$0.isEmpty }.joined(separator: " · ")
                                if !meta.isEmpty { Text(meta).font(.footnote).foregroundStyle(.secondary) }
                            } else {
                                Text("This listing may have closed or been removed.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.caption.bold())
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    ApplicationStatusLine(status: application.status, title: application.status.applicationTitle) {
                        ApplicationDates(application: application, compact: true)
                    }
                    if application.status == .offered, let offer = application.offer {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            let open = offer.responseDeadline > context.date
                            Label(open ? "Respond by \(offer.responseDeadline.formatted(date: .abbreviated, time: .shortened))"
                                       : "Response deadline passed", systemImage: "clock")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(open ? UfuqTheme.action : UfuqTheme.destructive)
                        }
                    }
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(draft ? "View saved draft" : application.status.nextActionTitle)

            if draft {
                if let reason = store.placementRestriction {
                    Label(reason, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                } else if let opportunity, opportunity.status == .published {
                    NavigationLink {
                        LiveApplicationForm(store: store, opportunity: opportunity)
                    } label: {
                        Label(application.status.nextActionTitle, systemImage: "square.and.pencil")
                    }
                    .buttonStyle(DirectoryGlassButtonStyle())
                } else {
                    Label("This opportunity is no longer accepting applications.", systemImage: "clock.badge.xmark")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if application.status.canWithdraw {
                Divider()
                WithdrawApplicationButton(store: store, application: application, compact: true) {
                    showingWithdrawalSuccess = true
                }
            }
        }
    }

    private var emptySymbol: String {
        switch section {
        case .active: "doc.text"
        case .drafts: "square.and.pencil"
        case .history: "clock"
        }
    }

    private var emptyTitle: String {
        switch section {
        case .active: "No active applications"
        case .drafts: "No saved drafts"
        case .history: "No application history"
        }
    }

    private var emptyMessage: String {
        switch section {
        case .active: "Submitted applications and offers will appear here."
        case .drafts: "Start an application from Explore and save it to continue later."
        case .history: "Accepted, declined, unsuccessful and withdrawn applications will appear here."
        }
    }
}

struct ApplicationStatusView: View {
    @Bindable var store: LiveApplications
    let applicationID: String
    var showsOffer = true
    @State private var cvPreview: CVPreviewSource?
    @State private var showingWithdrawalSuccess = false

    private var application: Application? { store.applications.first { $0.id == applicationID } }
    private var presentsOffer: Bool {
        guard showsOffer, let application else { return false }
        return application.offer != nil || [.offered, .accepted, .declined].contains(application.status)
    }

    var body: some View {
        WorkspacePage(title: presentsOffer ? "Placement Offer" : "Application") {
            if let application, presentsOffer {
                if let offer = application.offer {
                    StudentPlacementOfferView(store: store, application: application, offer: offer)
                } else {
                    UfuqGlassCard {
                        Label("Offer unavailable", systemImage: "doc.text")
                            .font(.headline)
                        Text("The offer terms aren’t available. Refresh to try again.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Retry") { Task { await store.load() } }
                            .buttonStyle(DirectoryGlassButtonStyle())
                    }
                }
            } else if let application {
                let opportunity = store.opportunities.first { $0.id == application.opportunityID }
                UfuqGlassCard {
                    SupervisionStatusBadge(text: application.status.applicationTitle, color: application.status.indicatorColor)
                    Text(opportunity?.title ?? "Opportunity unavailable")
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let opportunity {
                        VStack(alignment: .leading, spacing: 8) {
                            if !opportunity.organizationName.isEmpty {
                                Label(opportunity.organizationName, systemImage: "building.2")
                            }
                            Label([opportunity.arrangement.rawValue.capitalized, opportunity.location]
                                .filter { !$0.isEmpty }.joined(separator: " · "), systemImage: "location")
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    } else {
                        Text("This listing may have closed or is no longer available.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if application.status != .accepted {
                        Text(application.status.studentGuidance)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Divider()
                    ApplicationDates(application: application, compact: false)
                }

                if let cv = application.snapshot?.cv {
                    CVAttachmentRow(fileName: cv.fileName) {
                        cvPreview = CVPreviewSource(document: cv)
                    }
                }

                UfuqGlassCard {
                    applicationAnswer("Motivation", text: application.motivation.isEmpty
                                      ? "No motivation saved." : application.motivation)
                    if !application.relevantExperience.isEmpty {
                        Divider()
                        applicationAnswer("Relevant experience", text: application.relevantExperience)
                    }
                    if let snapshot = application.snapshot, !snapshot.programme.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Programme")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(snapshot.programme).font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if application.status.canWithdraw {
                    WithdrawApplicationButton(store: store, application: application) {
                        showingWithdrawalSuccess = true
                    }
                }
            } else {
                ContentUnavailableView("Application Unavailable", systemImage: "doc.text",
                    description: Text("Return to My applications and refresh your records."))
            }
        }
        .sheet(item: $cvPreview) { source in
            CVPreviewSheet(source: source, uid: store.account.id)
        }
        .alert("Application withdrawn", isPresented: $showingWithdrawalSuccess) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("You can find this application in History.")
        }
    }

    private func applicationAnswer(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

private struct ApplicationOpportunityThumbnail: View {
    let url: URL?

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [UfuqTheme.action.opacity(0.45), UfuqTheme.ink.opacity(0.85)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "briefcase")
                .font(.title3)
                .foregroundStyle(UfuqTheme.onAction.opacity(0.9))
        }
    }
}

private struct ApplicationDates: View {
    let application: Application
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if application.status == .draft {
                Text("Saved \(application.updatedAt.formatted(date: .abbreviated, time: .omitted))")
            } else {
                if let submitted = application.submittedAt {
                    Text("Submitted \(submitted.formatted(date: .abbreviated, time: .omitted))")
                } else {
                    Text("Created \(application.createdAt.formatted(date: .abbreviated, time: .omitted))")
                }
                if !compact || application.status == .reviewing || application.status == .shortlisted || application.status.section == .history {
                    Text("Updated \(application.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                }
            }
        }.font(.caption).foregroundStyle(.secondary)
    }
}

private struct WithdrawApplicationButton: View {
    @Bindable var store: LiveApplications
    let application: Application
    var compact = false
    let onSuccess: () -> Void
    @State private var confirming = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if compact {
                Button(role: .destructive) { confirming = true } label: {
                    withdrawLabel
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(UfuqTheme.destructive)
                }
                .buttonStyle(.plain)
            } else {
                Button(role: .destructive) { confirming = true } label: {
                    withdrawLabel
                }
                .buttonStyle(UfuqDestructiveButtonStyle())
            }
        }
        .disabled(store.busy || store.withdrawingIDs.contains(application.id))
        .alert("Withdraw this application?", isPresented: $confirming) {
            Button("Withdraw application", role: .destructive) {
                Task {
                    guard !store.withdrawingIDs.contains(application.id) else { return }
                    do {
                        try await store.withdraw(applicationID: application.id)
                        // The parent owns success presentation because this button disappears after withdrawal.
                        onSuccess()
                    } catch { errorMessage = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("You will no longer be considered for this opportunity.")
        }
        .alert("Unable to withdraw", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var withdrawLabel: some View {
        if store.withdrawingIDs.contains(application.id) {
            ProgressView("Withdrawing…").tint(UfuqTheme.destructive)
        } else {
            Text("Withdraw application")
        }
    }
}


/// Notification links resolve the current owner's application from Firestore.
struct StudentApplicationStatusDestination: View {
    @State private var store: LiveApplications
    @State private var loaded = false
    let applicationID: String

    init(account: UserAccount, applicationID: String) {
        _store = State(initialValue: LiveApplications(account: account))
        self.applicationID = applicationID
    }

    var body: some View {
        Group {
            if loaded {
                ApplicationStatusView(store: store, applicationID: applicationID)
            } else if let error = store.error {
                ContentUnavailableView {
                    Label("Unable to Load Application", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { Task { await load() } }
                }
            } else {
                UfuqLoadingView("Loading application…")
            }
        }
        .task { await load() }
    }

    private func load() async {
        await store.load()
        loaded = store.error == nil
    }
}
