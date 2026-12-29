import SwiftUI
import UfuqModels

// MARK: - Explore
struct DiscoveryView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account {
            LiveDiscoveryContent(account: account).id(account.id)
        }
    }
}

private struct LiveDiscoveryContent: View {
    @State private var store: LiveApplications
    @State private var savedStore: SavedOpportunitiesStore

    init(account: UserAccount) {
        _store = State(initialValue: LiveApplications(account: account))
        _savedStore = State(initialValue: SavedOpportunitiesStore(userID: account.id))
    }

    @State private var searchText = ""
    @State private var selectedLocation = "All"
    @State private var sortByClosingSoon = false
    @State private var selectedProgramme = "All"
    @State private var showProgrammePicker = false
    @State private var visibleCount = 10
    @State private var selectedID: String?
    @State private var loading = true

    private var hasActiveFilters: Bool {
        !searchText.isEmpty || selectedLocation != "All" || sortByClosingSoon || selectedProgramme != "All"
    }

    private func resetFilters() {
        searchText = ""
        selectedLocation = "All"
        sortByClosingSoon = false
        selectedProgramme = "All"
    }

    private var opportunities: [Opportunity] {
        store.opportunities.filter { $0.status == .published }
    }

    private var filteredOpportunities: [Opportunity] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = opportunities.filter { opp in
            let matchesSearch = opp.matchesDiscoverySearch(query)
            let matchesLocation: Bool
            switch selectedLocation {
            case "Remote": matchesLocation = opp.arrangement == .remote
            case "On campus": matchesLocation = opp.location.localizedCaseInsensitiveContains("campus")
            case "Manama": matchesLocation = opp.location.localizedCaseInsensitiveContains("Manama")
            default: matchesLocation = true
            }
            let matchesProgramme = selectedProgramme == "All" || opp.eligibility.localizedCaseInsensitiveContains(selectedProgramme)
            return matchesSearch && matchesLocation && matchesProgramme
        }
        return sortByClosingSoon ? matches.sorted {
            ($0.applicationDeadline ?? .distantFuture) < ($1.applicationDeadline ?? .distantFuture)
        } : matches
    }

    private var savedOpportunitiesCount: Int {
        let ids = savedStore.savedIDs
        return store.opportunities.filter { ids.contains($0.id) }.count
    }

    private var savedLinkButton: some View {
        NavigationLink {
            SavedView(fromExplore: true)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: savedOpportunitiesCount > 0 ? "bookmark.fill" : "bookmark")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
                Text("Saved")
                    .font(.subheadline.weight(.semibold))
                if savedOpportunitiesCount > 0 {
                    Text("\(savedOpportunitiesCount)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(UfuqTheme.onAction)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(UfuqTheme.action, in: Capsule())
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(UfuqTheme.action)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .glassControl(selected: savedOpportunitiesCount > 0, radius: 22)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(savedOpportunitiesCount > 0 ? "Saved opportunities, \(savedOpportunitiesCount)" : "Saved opportunities")
        .accessibilityHint("Opens your saved opportunities")
    }

    var body: some View {
        let results = filteredOpportunities
        WorkspacePage(title: "Explore", presentation: .root) {
            if !loading && store.error == nil {
                radar
            }
            UfuqSearchField(title: "Search opportunities", text: $searchText)
            filters
            HStack {
                if !loading && store.error == nil {
                    Text(results.count == 1 ? "1 result" : "\(results.count) results")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if hasActiveFilters {
                    Button("Reset") { resetFilters() }
                        .accessibilityLabel("Reset filters")
                        .font(.subheadline).foregroundStyle(UfuqTheme.action)
                        .frame(minHeight: 44)
                }
                Spacer()
                savedLinkButton
            }
            if loading {
                UfuqLoadingView("Loading opportunities…").frame(maxWidth: .infinity)
            } else if let error = store.error ?? savedStore.errorMessage {
                UfuqGlassCard {
                    Label("Couldn’t refresh Explore", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry") { Task { await reload() } }
                        .buttonStyle(DirectoryGlassButtonStyle())
                        .disabled(store.busy || savedStore.loading)
                }
            } else if results.isEmpty {
                ContentUnavailableView {
                    Label(opportunities.isEmpty ? "No opportunities yet" : "No matching opportunities",
                          systemImage: "magnifyingglass")
                } description: {
                    Text(opportunities.isEmpty ? "Published opportunities will appear here." :
                        "Try another search or clear your filters.")
                }
            }
            if !results.isEmpty {
                OpportunityGrid(opportunities: results, savedStore: savedStore,
                                visibleCount: $visibleCount, selectedID: $selectedID, showsBanner: true, showRequirements: true, showsTotal: false)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: searchText) { visibleCount = 10 }
        .onChange(of: selectedProgramme) { visibleCount = 10 }
        .onChange(of: selectedLocation) { visibleCount = 10 }
        .onChange(of: sortByClosingSoon) { visibleCount = 10 }
        .task { await reload() }
        .refreshable { await reload() }
        .fullScreenCover(isPresented: $showProgrammePicker) {
            ProgrammePickerSheet(selectedProgramme: $selectedProgramme)
                .presentationBackground(.clear)
        }
        .navigationDestination(item: $selectedID) { id in
            if let opportunity = store.opportunities.first(where: { $0.id == id }) {
                OpportunityDetailView(opportunity: opportunity, savedStore: savedStore)
            }
        }
        .toolbar(.visible, for: .tabBar)
    }

    private func reload() async {
        guard savedStore.busyIDs.isEmpty else { return }
        async let catalogue: Void = store.loadDashboardRecords()
        async let bookmarks: Void = savedStore.load()
        _ = await (catalogue, bookmarks)
        loading = false
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button { showProgrammePicker = true } label: {
                    UfuqFilterChip(label: "Programme", value: selectedProgramme == "All" ? nil : selectedProgramme,
                                   fallback: "Programme")
                }
                .buttonStyle(.plain)
                Menu {
                    Picker("Location", selection: $selectedLocation) {
                        Text("All locations").tag("All")
                        Text("Manama").tag("Manama")
                        Text("On campus").tag("On campus")
                        Text("Remote").tag("Remote")
                    }
                } label: {
                    UfuqFilterChip(label: "Location", value: selectedLocation == "All" ? nil : selectedLocation,
                                   fallback: "Location")
                }
                Menu {
                    Picker("Sort by", selection: $sortByClosingSoon) {
                        Text("Default order").tag(false)
                        Text("Closing soon").tag(true)
                    }
                } label: {
                    UfuqFilterChip(label: "Sort by", value: sortByClosingSoon ? "Closing soon" : nil,
                                   fallback: "Sort by")
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollClipDisabled()
    }

    private var radar: some View {
        let profile = store.profile
        let matches = profile.map {
            RecommendationMatcher.recommend(profile: $0, opportunities: opportunities,
                excluding: Set(store.applications.map(\.opportunityID)))
        } ?? []
        let highlights = matches.prefix(2).compactMap { match in
            opportunities.first { $0.id == match.opportunityID }?.title
        }
        return NavigationLink {
            RecommendationsView(account: store.account, profile: profile)
        } label: {
            UfuqGlassCard {
                HStack {
                    Text("Orbit Radar").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                OrbitRadarScan(count: highlights.count)
                    .frame(height: 110)
                    .accessibilityHidden(true)
                ForEach(highlights.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        Circle().fill(OrbitRadarScan.tint(index)).frame(width: 8, height: 8)
                        Text(highlights[index]).font(.subheadline).lineLimit(1)
                    }
                }
                Text(radarSummary(profile: profile, count: matches.count))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
    }

    private func radarSummary(profile: StudentProfile?, count: Int) -> String {
        guard profile?.recommendationConsent == true else { return "About personalised recommendations" }
        if count == 0 { return "No profile matches yet" }
        return count == 1 ? "1 recommended opportunity" : "\(count) recommended opportunities"
    }
}

private struct OrbitRadarScan: View {
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false

    static func tint(_ index: Int) -> Color {
        index == 0 ? UfuqTheme.gold : UfuqTheme.action
    }

    // Decorative planets stay clear of the middle ring reserved for actual matches.
    private func drawPlanets(in canvas: inout GraphicsContext, center: CGPoint, radius: CGFloat,
                             time: Double, sweep: Double) {
        let planets: [(String, Double, Double, Double)] = [
            ("JourneyOrbit", 0.16, 1, 0.25),
            ("JourneyLaunch", 0.45, 0.4, 0.18),
            ("JourneyFirstContact", 0.66, 1, 0.20),
            ("JourneyFinalOrbit", 0.88, 1, 0.15)
        ]
        for (index, planet) in planets.enumerated() {
            let (asset, angle, orbit, scale) = planet
            let position = angle + 0.035 * sin(time * 0.55 + Double(index) * 2)
            let glow = max(0, 1 - abs(sweep - position) / 0.11)
            let x = center.x - cos(position * .pi) * radius * orbit
            let y = center.y - sin(position * .pi) * radius * orbit
            let image = canvas.resolve(Image(asset))
            let side = radius * scale * (1 + 0.16 * glow)
            let factor = side / max(1, image.size.width, image.size.height)
            let width = image.size.width * factor
            let height = image.size.height * factor
            canvas.drawLayer { layer in
                layer.addFilter(.shadow(color: UfuqTheme.action.opacity(0.2 + glow * 0.65),
                                        radius: 3 + glow * 4))
                layer.draw(image, in: CGRect(x: x - width / 2, y: y - height / 2,
                                             width: width, height: height))
            }
        }
    }

    var body: some View {
        let paused = reduceMotion || scenePhase != .active || !visible
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let phase = paused ? 0.62 : (1 - cos(time * .pi / 3)) / 2
            Canvas { canvas, size in
                let center = CGPoint(x: size.width / 2, y: size.height - 5)
                let radius = min(center.x - 6, center.y - 2) * 0.94
                guard radius > 0 else { return }
                let accent = UfuqTheme.action
                for scale in [0.4, 0.68, 1.0] {
                    var arc = Path()
                    arc.addArc(center: center, radius: radius * scale,
                               startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                    canvas.stroke(arc, with: .color(accent.opacity(0.32)), lineWidth: 1.5)
                }

                func point(_ fraction: Double, _ distance: CGFloat) -> CGPoint {
                    CGPoint(x: center.x - cos(fraction * .pi) * distance,
                            y: center.y - sin(fraction * .pi) * distance)
                }
                // A soft fan follows the scanner in either direction.
                var fan = Path()
                fan.move(to: center)
                fan.addArc(center: center, radius: radius,
                           startAngle: .degrees(180 + 180 * max(0, phase - 0.09)),
                           endAngle: .degrees(180 + 180 * min(1, phase + 0.09)), clockwise: false)
                fan.closeSubpath()
                canvas.fill(fan, with: .color(accent.opacity(0.11)))
                var beam = Path()
                beam.move(to: center)
                beam.addLine(to: point(phase, radius))
                canvas.stroke(beam, with: .color(accent.opacity(0.85)), lineWidth: 1.5)
                canvas.fill(Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)),
                            with: .color(accent))

                drawPlanets(in: &canvas, center: center, radius: radius,
                            time: paused ? 0 : time, sweep: phase)

                // One short fly-by per cycle, behind the recommendation markers.
                let flight = time.truncatingRemainder(dividingBy: 16) / 3.6
                if !paused && flight < 1 {
                    let rocket = canvas.resolve(Image("LaunchReadyRocket"))
                    let height = radius * 0.34
                    let width = height * rocket.size.width / max(1, rocket.size.height)
                    let span = size.width + 2 * height
                    let lift = radius * 0.48
                    canvas.drawLayer { layer in
                        layer.translateBy(x: span * flight - height,
                                          y: center.y - radius * 0.32 - lift * sin(.pi * flight))
                        layer.rotate(by: .radians(.pi / 2 - atan(lift * .pi * cos(.pi * flight) / span)))
                        layer.draw(rocket, in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
                    }
                }

                for index in 0..<count {
                    let angle = index == 0 ? 0.29 : 0.71
                    let p = point(angle, radius * 0.68)
                    let pulse = paused ? 0 : max(0, 1 - abs(phase - angle) * 6)
                    let tint = Self.tint(index)
                    let halo = CGFloat(9 + 10 * pulse)
                    canvas.fill(Path(ellipseIn: CGRect(x: p.x - halo, y: p.y - halo,
                                                       width: halo * 2, height: halo * 2)),
                                with: .color(tint.opacity(0.14 + 0.16 * pulse)))
                    canvas.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)),
                                with: .color(tint))
                }
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
}

// MARK: - Opportunity details
struct OpportunityDetailView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    let opportunity: Opportunity
    var savedStore: SavedOpportunitiesStore?
    var previewOnly = false

    var body: some View {
        if let account = authentication.account {
            LiveOpportunityDetail(
                account: account, opportunity: opportunity, savedStore: savedStore,
                previewOnly: previewOnly || authentication.role != .student
            )
            .id(account.id)
        }
    }
}

struct OpportunityPhotoBanner: View {
    let coverImage: CloudinaryImage?
    let height: CGFloat
    let cornerRadius: CGFloat

    init(opportunity: Opportunity, height: CGFloat, cornerRadius: CGFloat) {
        self.init(coverImage: opportunity.coverImage, height: height, cornerRadius: cornerRadius)
    }

    init(coverImage: CloudinaryImage?, height: CGFloat, cornerRadius: CGFloat) {
        self.coverImage = coverImage
        self.height = height
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        if let url = coverImage?.secureURL, url.scheme == "https" {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .overlay { image.resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                case .failure:
                    fallbackBanner
                case .empty:
                    ZStack {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .fill(UfuqTheme.border)
                            .frame(height: height)
                        ProgressView()
                    }
                @unknown default:
                    fallbackBanner
                }
            }
        } else {
            fallbackBanner
        }
    }

    private var fallbackBanner: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(
                    LinearGradient(
                        colors: [UfuqTheme.action.opacity(0.45), UfuqTheme.ink.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(height: height)

            Image(systemName: "briefcase")
                .font(.title)
                .foregroundStyle(UfuqTheme.onAction.opacity(0.9))
                .padding(14)
        }
    }
}

struct OpportunityDetailContent: View {
    let draft: OpportunityDraft

    private var duration: String? {
        let start = draft.startDate?.formatted(date: .abbreviated, time: .omitted)
        let end = draft.endDate?.formatted(date: .abbreviated, time: .omitted)
        switch (start, end) {
        case let (start?, end?): return "\(start) – \(end)"
        case let (start?, nil): return "Starts \(start)"
        case let (nil, end?): return "Ends \(end)"
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            OpportunityPhotoBanner(coverImage: draft.coverImage, height: 185, cornerRadius: 14)
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text(draft.title.isEmpty ? "Untitled opportunity" : draft.title)
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if !draft.organizationName.isEmpty {
                    Label(draft.organizationName, systemImage: "building.2")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            placementDetails
            roleDetails
            requirements
        }
    }

    private var placementDetails: some View {
        UfuqGlassCard {
            let mode = draft.arrangement == .onsite ? "On-site" : draft.arrangement.rawValue.capitalized
            DirectoryDetailRow("Location", [mode, draft.location].filter { !$0.isEmpty }.joined(separator: " · "),
                               symbol: "mappin.and.ellipse")
            if let duration {
                Divider()
                DirectoryDetailRow("Placement dates", duration, symbol: "calendar")
            }
            if let capacity = Int(draft.capacityText) {
                Divider()
                DirectoryDetailRow("Capacity", capacity == 1 ? "1 place" : "\(capacity) places", symbol: "person.2")
            }
            Divider()
            DirectoryDetailRow("Application deadline",
                               draft.applicationDeadline?.formatted(date: .abbreviated, time: .shortened) ?? "No deadline set",
                               symbol: "clock")
        }
    }

    private var roleDetails: some View {
        UfuqGlassCard {
            descriptionSection("Role overview", draft.description)
            if !draft.objectives.isEmpty {
                Divider()
                descriptionSection("Objectives", draft.objectives)
            }
            if !draft.skillClusters.isEmpty {
                Divider()
                DirectoryDetailRow("Focus areas", draft.skillClusters.map(\.displayName).joined(separator: " · "),
                                   symbol: "sparkles")
            }
            Divider()
            let deliverables = draft.deliverables.trimmingCharacters(in: .whitespacesAndNewlines)
            descriptionSection("Key deliverables", deliverables.isEmpty
                               ? "Confirm deliverables with your supervisor." : deliverables)
        }
    }

    private func descriptionSection(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).lineSpacing(3).textSelection(.enabled)
        }
    }

    private var requirements: some View {
        UfuqGlassCard {
            if !draft.eligibility.isEmpty {
                DirectoryDetailRow("Eligibility", draft.eligibility, symbol: "checklist")
                Divider()
            }
            if draft.cvRequired {
                DirectoryDetailRow("Application", "CV required", symbol: "doc.text")
                Divider()
            }
            DirectoryDetailRow("Supervision", "Confirm supervision details with the placement provider.",
                               symbol: "person.2")
            Divider()
            DirectoryDetailRow("Academic credit", "Bahrain Polytechnic confirms credit and workload.",
                               symbol: "graduationcap")
        }
    }

}

private struct LiveOpportunityDetail: View {
    @State private var store: LiveApplications
    @State private var loaded = false
    let opportunity: Opportunity
    let savedStore: SavedOpportunitiesStore?
    let previewOnly: Bool

    init(account: UserAccount, opportunity: Opportunity, savedStore: SavedOpportunitiesStore?, previewOnly: Bool) {
        _store = State(initialValue: LiveApplications(account: account))
        self.opportunity = opportunity
        self.savedStore = savedStore
        self.previewOnly = previewOnly
    }

    private var applyButtonLabel: String {
        guard let application = store.application(for: opportunity.id) else { return "Apply for placement" }
        if application.offer != nil { return "View offer" }
        return application.status == .draft ? "Continue draft" : "Review application"
    }

    var body: some View {
        WorkspacePage(title: previewOnly ? "Opportunity preview" : "Opportunity details") {
            OpportunityDetailContent(draft: OpportunityDraft(opportunity: opportunity))
        }
        .toolbar(.visible, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !previewOnly { studentActions }
        }
        .task {
            if !previewOnly { await load() }
        }
    }

    private var studentActions: some View {
        VStack(spacing: UfuqTheme.compactSpacing) {
            if let error = savedStore?.errorMessage {
                Text(error).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
            HStack(spacing: UfuqTheme.contentSpacing) {
                if let savedStore {
                    OpportunityBookmarkButton(opportunity: opportunity, savedStore: savedStore)
                        .disabled(savedStore.loading)
                }
                applicationAction
            }
        }
        .frame(maxWidth: 602)
        .padding(.horizontal, WorkspaceStyle.inset)
        .padding(.vertical, UfuqTheme.contentSpacing)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private var applicationAction: some View {
        if loaded, let reason = store.placementRestriction,
           (store.application(for: opportunity.id)?.status ?? .draft) == .draft {
            if store.placementState == .active {
                Label("Project active", systemImage: "lock.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(UfuqTheme.action.opacity(0.12), in: Capsule())
                    .accessibilityLabel(reason)
            } else if store.placementState == .failed {
                Button("Retry check") { Task { await load() } }
                    .buttonStyle(DirectoryGlassButtonStyle())
                    .accessibilityHint(reason)
            } else {
                UfuqLoadingView().accessibilityLabel(reason)
            }
        } else if loaded, let application = store.application(for: opportunity.id), application.status != .draft {
            NavigationLink {
                ApplicationStatusView(store: store, applicationID: application.id)
            } label: {
                Text(applyButtonLabel)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
        } else if loaded {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                if opportunity.status != .published || (opportunity.applicationDeadline ?? .distantFuture) <= context.date {
                    Label("Applications closed", systemImage: "lock.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                } else {
                    applyLink
                }
            }
        } else if store.error != nil {
            Button("Retry loading application") { Task { await load() } }
                .buttonStyle(UfuqPrimaryButtonStyle())
        } else {
            UfuqLoadingView("Loading application…")
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
    }

    private var applyLink: some View {
        NavigationLink {
            LiveApplicationForm(store: store, opportunity: opportunity)
        } label: {
            Label(applyButtonLabel, systemImage: "paperplane")
        }
        .buttonStyle(UfuqPrimaryButtonStyle())
    }

    private func load() async {
        await store.load()
        loaded = store.error == nil
    }
}
