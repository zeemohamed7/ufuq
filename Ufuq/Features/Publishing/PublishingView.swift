import SwiftUI
import UfuqModels

struct PublishingView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var scheme
    @State private var readOnly = false
    @State private var previewing: Opportunity?
    @State private var showPreview = false
    @State private var reviewing: Opportunity?
    @State private var showApplicants = false
    @State private var applications: [String: [Application]] = [:]
    @State private var unavailableCounts: Set<String> = []
    @State private var loadedSession: String?
    @State private var listings: [Opportunity] = []
    @State private var loading = true
    @State private var busy = false
    @State private var error: String?
    @Environment(\.showSuccess) private var showSuccess
    @State private var filter: OpportunityStatus?
    @State private var editing: Opportunity?
    @State private var editorID = UUID()
    @State private var showEditor = false
    @State private var pending: PostingAction?
    @State private var requestID = UUID()

    private let presentation: WorkspacePresentation
    @State private var search = ""
    @State private var visibleCount = 10

    init(initialFilter: OpportunityStatus? = nil, presentation: WorkspacePresentation = .pushed) {
        self.presentation = presentation
        _filter = State(initialValue: initialFilter)
    }

    private var authorized: Bool { authentication.role == .industryPartner }
    private var sessionKey: String { "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")" }
    private var matches: [Opportunity] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return listings }
        return listings.filter {
            $0.title.localizedStandardContains(query)
        }
    }

    var body: some View {
        let searched = matches
        let results = searched.filter { filter == nil || $0.status == filter }
        WorkspacePage(title: "Postings", presentation: presentation) {
            if authorized {
                UfuqSearchFilters {
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        UfuqSearchField(title: "Search by title", text: $search)
                        Button {
                            readOnly = false
                            editing = nil
                            editorID = UUID()
                            showEditor = true
                        } label: {
                            UfuqFilterIcon(symbol: "plus", selected: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Create opportunity")
                        .disabled(busy)
                    }
                    UfuqFilterBar(
                        label: "Listing status", selection: $filter, options: [nil, .draft, .published, .closed],
                        title: { status in
                            let label = status?.rawValue.capitalized ?? "All"
                            guard !loading, error == nil || !listings.isEmpty else { return label }
                            let count = status.map { value in searched.filter { $0.status == value }.count } ?? searched.count
                            return "\(label) \(count)"
                        }, symbol: { status in
                            switch status {
                            case nil: "tray"
                            case .draft: "square.and.pencil"
                            case .published: "megaphone"
                            case .closed: "lock"
                            }
                        }
                    )
                }
                if let error {
                    UfuqGlassCard {
                        Label("Unable to Complete Request", systemImage: "exclamationmark.triangle").font(.headline)
                        Text(error).font(.subheadline)
                        Button("Refresh listings") { Task { await load() } }.disabled(busy)
                    }
                }
                if loading { UfuqPageLoadingView("Loading your opportunities…").frame(maxWidth: .infinity) }
                else if results.isEmpty && error == nil {
                    if listings.isEmpty {
                        ContentUnavailableView("No postings yet", systemImage: "doc.text",
                                               description: Text("Tap + to create an opportunity."))
                    } else {
                        ContentUnavailableView {
                            Label("No matching postings", systemImage: "magnifyingglass")
                        } actions: {
                            Button("Clear filters") { search = ""; filter = nil }
                                .foregroundStyle(UfuqTheme.action)
                        }
                    }
                } else {
                    LazyVStack(spacing: UfuqTheme.spacing) {
                        ForEach(results.prefix(visibleCount)) { listing in listingCard(listing) }
                    }
                    if results.count > 10 {
                        UfuqPaginationControl(visibleCount: $visibleCount, total: results.count, pageSize: 10)
                    }
                }
                if busy { UfuqLoadingView("Updating opportunity…").frame(maxWidth: .infinity) }
                Color.clear.frame(height: 40).accessibilityHidden(true)
            } else {
                ContentUnavailableView("Publisher Access Required", systemImage: "lock",
                    description: Text("Sign in as an industry partner to manage opportunities."))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: search) { visibleCount = 10 }
        .onChange(of: filter) { visibleCount = 10 }
        .toolbar(.visible, for: .tabBar)
        .task(id: sessionKey) { await load() }
        .refreshable { await Task { @MainActor in await load() }.value }
        .navigationDestination(isPresented: $showEditor) {
            OpportunityEditorView(original: editing, readOnly: readOnly, onSaved: { Task { await load() } }).id(editorID)
        }
        .navigationDestination(isPresented: $showPreview) {
            if let previewing {
                OpportunityDetailPage(title: "Preview", draft: OpportunityDraft(opportunity: previewing)) {
                    EmptyView()
                }
                .toolbar(.visible, for: .navigationBar)
                .toolbar {
                    if authorized, previewing.canManagePosting(authentication.account?.id),
                       previewing.status == .draft {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink {
                                OpportunityEditorView(original: previewing, onSaved: { Task { await load() } })
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                        }
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showApplicants) {
            if let reviewing { OpportunityApplicantsView(listing: reviewing) }
        }
        .ufuqConfirmation(pending?.title ?? "Confirm action", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            if let action = pending {
                Button(action.title, role: action.kind == .delete ? .destructive : nil) {
                    pending = nil
                    Task { await perform(action) }
                }
            }
        } message: {
            if let action = pending { Text(action.message) }
        }
    }

    private func open(_ listing: Opportunity, editing: Bool) {
        self.editing = listing; readOnly = !editing; editorID = UUID(); showEditor = true
    }

    private func listingCard(_ listing: Opportunity) -> some View {
        UfuqGlassCard {
            // Separate sibling controls avoid nesting menu/actions inside a button.
            Button {
                previewing = listing
                showPreview = true
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    if let image = listing.coverImage { OpportunityCoverImage(image: image) }
                    HStack(alignment: .top, spacing: 8) {
                        Text(listing.title.isEmpty ? "Untitled draft" : listing.title)
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        SupervisionStatusBadge(text: listing.status.rawValue.capitalized,
                                               color: OpportunityPalette.status(listing.status))
                    }
                    Text(listing.organizationName.isEmpty ? "Organisation not set" : listing.organizationName)
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    Text("\(listing.location.isEmpty ? "Location not set" : listing.location) · \(listing.arrangement == .onsite ? "On-site" : listing.arrangement.rawValue.capitalized)")
                        .font(.subheadline)
                    if listing.status == .draft {
                        Text("Not visible to students").font(.subheadline)
                    } else if let records = applications[listing.id] {
                        let newCount = records.filter { $0.status == .submitted }.count
                        Text("\(records.count) applications · \(newCount) new" + (listing.capacity.map { " · \($0) places" } ?? ""))
                            .font(.subheadline)
                    } else {
                        Text(unavailableCounts.contains(listing.id) ? "Application counts couldn’t load" : "Loading application counts…")
                            .font(.subheadline)
                    }
                    if listing.status != .closed {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            deadline(listing, now: context.date)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Opens the posting preview")
            if listing.status == .closed {
                Text("Duplicate to post again.").font(.caption)
            }
            HStack(spacing: 10) {
                Button {
                    switch listing.status {
                    case .draft: open(listing, editing: true)
                    case .published, .closed: reviewing = listing; showApplicants = true
                    }
                } label: {
                    Text(listing.status == .draft ? "Continue editing" : "Review applicants")
                }.buttonStyle(DirectoryGlassButtonStyle()).disabled(busy)
                Menu {
                    Button("Edit", systemImage: "pencil") { open(listing, editing: true) }.disabled(listing.status != .draft)
                    Button("Duplicate", systemImage: "plus.square.on.square") { Task { await duplicate(listing) } }
                    Button("Close", systemImage: "xmark.circle", role: .destructive) {
                        pending = PostingAction(listing: listing, kind: .close)
                    }.disabled(listing.status != .published)
                    if listing.status == .draft {
                        Button("Delete draft", role: .destructive) { pending = PostingAction(listing: listing, kind: .delete) }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                        .glassControl(radius: 22)
                }.accessibilityLabel("Actions for \(listing.title)").disabled(busy)
            }
        }
    }

    private func deadline(_ listing: Opportunity, now: Date) -> some View {
        let remaining = listing.applicationDeadline.map { $0.timeIntervalSince(now) }
        let urgent = listing.status != .closed && remaining.map { $0 > 0 && $0 <= 3 * 86400 } == true
        let text: String
        if let date = listing.applicationDeadline, let remaining {
            let days = max(1, Int(ceil(remaining / 86400)))
            let relative = remaining <= 0 ? "Deadline passed" : days >= 14 ? "Closes in \(Int(ceil(Double(days) / 7))) weeks" : days == 1 ? "Closes within 1 day" : "Closes in \(days) days"
            text = "\(relative) · \(date.formatted(.dateTime.day().month(.abbreviated).year()))"
        } else { text = "Deadline not set" }
        return Text(text).font(.caption)
            .foregroundStyle(urgent ? (scheme == .dark ? UfuqTheme.gold : Color(red: 0.48, green: 0.29, blue: 0.02)) : UfuqTheme.ink)
    }

    @MainActor private func duplicate(_ listing: Opportunity) async {
        guard !busy, let uid = authentication.account?.id else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let copy = try await OpportunityPostingService().save(OpportunityDraft(opportunity: listing), original: nil, uid: uid, newID: UUID().uuidString)
            guard authentication.account?.id == uid else { return }
            await load()
            open(copy, editing: true)
            showSuccess("Opportunity copied to drafts")
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func load() async {
        let request = UUID(); requestID = request
        if loadedSession != sessionKey || !authorized {
            listings = []; applications = [:]; unavailableCounts = []
            loadedSession = nil
        }
        loading = loadedSession == nil
        error = nil
        defer { if requestID == request { loading = false } }
        guard authorized, let account = authentication.account else { return }
        let key = sessionKey
        do {
            let loaded = try await OpportunityPostingService().listings(uid: account.id)
            guard !Task.isCancelled, requestID == request, sessionKey == key else { return }
            listings = loaded
            if let previewing, let refreshed = loaded.first(where: { $0.id == previewing.id }) {
                self.previewing = refreshed
            }
            loading = false
            loadedSession = key
            let ids = loaded.filter { $0.status != .draft }.map(\.id)
            let currentIDs = Set(ids)
            applications = applications.filter { currentIDs.contains($0.key) }
            unavailableCounts = []
            let uid = account.id
            try await concurrentReads(ids, read: { id -> (String, [Application]?) in
                let records = try? await OpportunityPostingService().applicants(opportunityID: id, uid: uid)
                return (id, records)
            }, consume: { result in
                guard requestID == request, sessionKey == key else { return }
                let (id, records) = result
                applications[id] = records
                if records == nil { unavailableCounts.insert(id) }
            })
        } catch {
            guard !Task.isCancelled, requestID == request, sessionKey == key else { return }
            listings = []; applications = [:]; unavailableCounts = []
            loadedSession = nil
            self.error = error.localizedDescription
        }
    }

    @MainActor private func perform(_ action: PostingAction) async {
        guard !busy, authorized, let account = authentication.account else { return }
        let key = sessionKey
        busy = true; error = nil
        defer { busy = false }
        do {
            let service = OpportunityPostingService()
            if action.kind == .delete { try await service.delete(action.listing, uid: account.id) }
            else { try await service.transition(action.listing, action: action.kind.rawValue, uid: account.id) }
            guard sessionKey == key else { return }
            showSuccess(action.kind == .delete ? "Draft deleted" : "Opportunity closed")
            await load()
        } catch {
            guard sessionKey == key else { return }
            self.error = error.localizedDescription
        }
    }
}

private struct PostingAction {
    enum Kind: String { case close, delete }
    let listing: Opportunity
    let kind: Kind
    var title: String {
        switch kind { case .close: "Close opportunity"; case .delete: "Delete draft" }
    }
    var message: String {
        switch kind {
        case .close: "This listing will stop appearing in Explore. Active applicants will be notified, and existing applications are kept."
        case .delete: "This permanently deletes your draft."
        }
    }
}
