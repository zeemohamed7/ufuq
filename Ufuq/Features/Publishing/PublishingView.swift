import SwiftUI
import UfuqModels

struct PublishingView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var scheme
    @State private var readOnly = false
    @State private var reviewing: Opportunity?
    @State private var showApplicants = false
    @State private var applications: [String: [Application]] = [:]
    @State private var unavailableCounts: Set<String> = []
    @State private var listings: [Opportunity] = []
    @State private var loading = true
    @State private var busy = false
    @State private var error: String?
    @State private var notice: String?
    @State private var filter: OpportunityStatus?
    @State private var editing: Opportunity?
    @State private var editorID = UUID()
    @State private var showEditor = false
    @State private var pending: PostingAction?
    @State private var requestID = UUID()

    init(initialFilter: OpportunityStatus? = nil) {
        _filter = State(initialValue: initialFilter)
    }

    private var authorized: Bool { authentication.role == .industryPartner }
    private var sessionKey: String { "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")" }
    private var visible: [Opportunity] { listings.filter { filter == nil || $0.status == filter } }

    var body: some View {
        WorkspacePage(title: "Opportunities") {
            if authorized {
                Button {
                    readOnly = false; editing = nil; editorID = UUID(); showEditor = true
                } label: { Label("Create opportunity", systemImage: "plus") }
                    .buttonStyle(UfuqPrimaryButtonStyle()).disabled(busy)
                UfuqFilterBar(
                    label: "Listing status", selection: $filter, options: [nil, .draft, .published, .closed],
                    title: { status in
                        guard let status else { return "All \(listings.count)" }
                        let count = listings.filter { $0.status == status }.count
                        return "\(status.rawValue.capitalized) \(count)"
                    }, symbol: { status in
                        switch status {
                        case nil: "tray"
                        case .draft: "square.and.pencil"
                        case .published: "megaphone"
                        case .closed: "lock"
                        }
                    }
                )
                if let notice { Text(notice).font(.subheadline).foregroundStyle(UfuqTheme.action) }
                if let error {
                    UfuqCard {
                        Label("Unable to Complete Request", systemImage: "exclamationmark.triangle").font(.headline)
                        Text(error).font(.subheadline)
                        Button("Refresh listings") { Task { await load() } }.disabled(busy)
                    }
                }
                if loading { UfuqLoadingView("Loading your opportunities…").frame(maxWidth: .infinity) }
                else if visible.isEmpty && error == nil {
                    ContentUnavailableView("No \((filter?.rawValue ?? "saved").capitalized) Opportunities", systemImage: "doc.text",
                                           description: Text("Create a draft to start a new listing."))
                } else {
                    ForEach(visible) { listing in listingCard(listing) }
                }
                if busy { UfuqLoadingView("Updating opportunity…").frame(maxWidth: .infinity) }
                Color.clear.frame(height: 40).accessibilityHidden(true)
            } else {
                ContentUnavailableView("Publisher Access Required", systemImage: "lock",
                    description: Text("Sign in as an industry partner to manage opportunities."))
            }
        }
        .toolbar(.visible, for: .tabBar)
        .task(id: sessionKey) { await load() }
        .refreshable { await load() }
        .navigationDestination(isPresented: $showEditor) {
            OpportunityEditorView(original: editing, readOnly: readOnly, onSaved: { Task { await load() } }).id(editorID)
        }
        .navigationDestination(isPresented: $showApplicants) {
            if let reviewing { OpportunityApplicantsView(listing: reviewing) }
        }
        .alert(pending?.title ?? "Confirm action", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            if let action = pending {
                Button(action.title, role: action.kind == .delete ? .destructive : nil) {
                    pending = nil
                    Task { await perform(action) }
                }
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            if let action = pending { Text(action.message) }
        }
    }

    private func open(_ listing: Opportunity, editing: Bool) {
        self.editing = listing; readOnly = !editing; editorID = UUID(); showEditor = true
    }

    private func listingCard(_ listing: Opportunity) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Separate sibling controls avoid nesting menu/actions inside a button.
            Button { open(listing, editing: false) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text(initials(listing.organizationName)).font(.subheadline.bold())
                            .frame(width: 48, height: 48)
                            .background(OpportunityPalette.status(listing.status).opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityHidden(true)
                        Text(listing.organizationName.isEmpty ? "Organization not set" : listing.organizationName)
                            .font(.subheadline.weight(.semibold)).lineLimit(2)
                        Spacer(minLength: 0)
                        Text(listing.status.rawValue.capitalized).font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundStyle(OpportunityPalette.status(listing.status))
                            .background(OpportunityPalette.status(listing.status).opacity(0.14), in: Capsule())
                    }
                    if let image = listing.coverImage { OpportunityCoverImage(image: image) }
                    Text(listing.title.isEmpty ? "Untitled draft" : listing.title).font(.headline)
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
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        deadline(listing, now: context.date)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Opens the listing")
            if listing.status == .closed {
                Text("Reopen isn’t available yet. Duplicate to create a new listing.").font(.caption)
            }
            HStack(spacing: 10) {
                Button {
                    switch listing.status {
                    case .draft: open(listing, editing: true)
                    case .published, .closed: reviewing = listing; showApplicants = true
                    }
                } label: {
                    Text(listing.status == .draft ? "Continue editing" : "Review applicants")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(listing.status == .published ? UfuqTheme.onAction : UfuqTheme.action)
                        .background(listing.status == .published ? UfuqTheme.action : .clear, in: Capsule())
                        .overlay { Capsule().stroke(UfuqTheme.action.opacity(0.6)) }
                }.disabled(busy)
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
                        .overlay { Circle().stroke(UfuqTheme.border) }
                }.accessibilityLabel("Actions for \(listing.title)").disabled(busy)
            }
        }.padding(16).foregroundStyle(UfuqTheme.ink)
            .background {
                Button { open(listing, editing: false) } label: {
                    RoundedRectangle(cornerRadius: 20).fill(UfuqTheme.surface)
                        .overlay {
                            RoundedRectangle(cornerRadius: 20).fill(LinearGradient(
                                colors: [OpportunityPalette.status(listing.status).opacity(0.07), .clear],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                }.buttonStyle(.plain).accessibilityHidden(true)
            }
            .overlay { RoundedRectangle(cornerRadius: 20).stroke(OpportunityPalette.status(listing.status).opacity(0.3)).allowsHitTesting(false) }
    }

    private func initials(_ name: String) -> String {
        let result = name.split(whereSeparator: { $0.isWhitespace }).prefix(2).compactMap(\.first).map(String.init).joined()
        return result.isEmpty ? "?" : result.uppercased()
    }

    private func deadline(_ listing: Opportunity, now: Date) -> some View {
        let remaining = listing.applicationDeadline.map { $0.timeIntervalSince(now) }
        let urgent = listing.status != .closed && remaining.map { $0 > 0 && $0 <= 3 * 86400 } == true
        let text: String
        if listing.status == .closed { text = "Closed" }
        else if let date = listing.applicationDeadline, let remaining {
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
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func load() async {
        let request = UUID(); requestID = request
        loading = true; error = nil; listings = []; applications = [:]; unavailableCounts = []
        defer { if requestID == request { loading = false } }
        guard authorized, let account = authentication.account else { return }
        let key = sessionKey
        do {
            let loaded = try await OpportunityPostingService().listings(uid: account.id)
            guard !Task.isCancelled, requestID == request, sessionKey == key else { return }
            listings = loaded
            loading = false
            for listing in loaded where listing.status != .draft {
                do {
                    let records = try await OpportunityPostingService().applicants(opportunityID: listing.id, uid: account.id)
                    guard !Task.isCancelled, requestID == request, sessionKey == key else { return }
                    applications[listing.id] = records
                } catch {
                    guard !Task.isCancelled, requestID == request, sessionKey == key else { return }
                    unavailableCounts.insert(listing.id)
                }
            }
        } catch {
            guard !Task.isCancelled, requestID == request, sessionKey == key else { return }
            self.error = error.localizedDescription
        }
    }

    @MainActor private func perform(_ action: PostingAction) async {
        guard !busy, authorized, let account = authentication.account else { return }
        let key = sessionKey
        busy = true; error = nil; notice = nil
        defer { busy = false }
        do {
            let service = OpportunityPostingService()
            if action.kind == .delete { try await service.delete(action.listing, uid: account.id) }
            else { try await service.transition(action.listing, action: action.kind.rawValue, uid: account.id) }
            guard sessionKey == key else { return }
            notice = action.kind == .delete ? "Draft deleted." : "Opportunity closed."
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
        case .close: "This listing will stop appearing in Explore. Existing applications are kept."
        case .delete: "This permanently deletes your draft."
        }
    }
}
