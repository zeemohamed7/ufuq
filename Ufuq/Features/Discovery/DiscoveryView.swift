import SwiftUI
import UfuqModels

// MARK: - Metadata from the current opportunity schema
private extension Opportunity {
    var coverPhotoURL: URL? {
        guard let url = coverImage?.secureURL, url.scheme == "https" else { return nil }
        return url
    }
    var cardCategoryLabel: String { "PLACEMENT" }
    var detailCategoryLabel: String { "INDUSTRY PLACEMENT" }
    var durationAndModeText: String {
        var parts = [arrangement.rawValue.capitalized, location]
        if let startDate, let endDate {
            parts.append("\(startDate.formatted(date: .abbreviated, time: .omitted)) – \(endDate.formatted(date: .abbreviated, time: .omitted))")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var closingDateShortText: String {
        applicationDeadline.map { "Closes \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "No closing date set"
    }
    var closingDateFullText: String { closingDateShortText }
}

// MARK: - 1. Main Explore Screen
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

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var searchText = ""
    @State private var selectedLocation = "All"
    @State private var sortByClosingSoon = false
    @State private var selectedProgramme = "All"
    @State private var showProgrammePicker = false
    @State private var didAppear = false

    // Adaptive grid columns: 1 column on iPhone, 2 columns on iPad
    private var gridColumns: [GridItem] {
        if horizontalSizeClass == .regular {
            return [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
        } else {
            return [GridItem(.flexible())]
        }
    }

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
        let matches = opportunities.filter { opp in
            let matchesSearch = searchText.isEmpty ||
                opp.title.localizedCaseInsensitiveContains(searchText) ||
                opp.organizationName.localizedCaseInsensitiveContains(searchText) ||
                opp.skillClusters.contains { $0.rawValue.localizedCaseInsensitiveContains(searchText) }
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
        opportunities.filter { savedStore.isSaved($0.id) }.count
    }

    private var resultsCountLabel: some View {
        Text(filteredOpportunities.count == 1 ? "1 opportunity" : "\(filteredOpportunities.count) opportunities")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }

    private var savedLinkButton: some View {
        NavigationLink {
            SavedView()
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
            .background {
                Capsule()
                    .fill(UfuqTheme.surface)
                    .overlay {
                        Capsule().fill(UfuqTheme.action.opacity(0.12))
                    }
            }
            .overlay {
                Capsule()
                    .strokeBorder(UfuqTheme.action.opacity(0.35), lineWidth: 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(savedOpportunitiesCount > 0 ? "Saved opportunities, \(savedOpportunitiesCount)" : "Saved opportunities")
        .accessibilityHint("Opens your saved opportunities")
    }

    var body: some View {
        ScrollView {

            VStack(spacing: UfuqTheme.spacing) {
                if store.busy { ProgressView("Loading opportunities…") }
                if let error = store.error {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Retry") { Task { await store.load() } }
                }
                // 1. AI Orbit Radar Card
                AIOrbitRadarCard()

                // 2. Search Bar
                HStack(spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search title, organisation or skill...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.body)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                                                .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(UfuqTheme.border, lineWidth: 1)
                }

                // 4. Secondary Filter Chips
                HStack(spacing: 10) {
                    Menu {
                        Picker("Location & eligibility", selection: $selectedLocation) {
                            Text("All locations").tag("All")
                            Text("Manama (Hybrid)").tag("Manama")
                            Text("On campus").tag("On campus")
                            Text("Remote").tag("Remote")
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(selectedLocation == "All" ? "Location & eligibility" : selectedLocation)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .font(.subheadline)
                        .foregroundStyle(selectedLocation == "All" ? UfuqTheme.ink : UfuqTheme.action)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            selectedLocation == "All" ? UfuqTheme.surface : UfuqTheme.action.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                                .strokeBorder(
                                    selectedLocation == "All" ? UfuqTheme.border : UfuqTheme.action,
                                    lineWidth: 1
                                )
                        }
                    }

                    Button {
                        withAnimation {
                            sortByClosingSoon.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("Closing soon")
                            Image(systemName: sortByClosingSoon ? "checkmark" : "chevron.down")
                                .font(.caption2)
                        }
                        .font(.subheadline)
                        .foregroundStyle(sortByClosingSoon ? UfuqTheme.action : UfuqTheme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            sortByClosingSoon ? UfuqTheme.action.opacity(0.12) : UfuqTheme.surface,
                            in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                                .strokeBorder(
                                    sortByClosingSoon ? UfuqTheme.action : UfuqTheme.border,
                                    lineWidth: 1
                                )
                        }
                    }

                    Spacer()
                }

                // 5. Results Counter and Saved Link
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        resultsCountLabel
                        Spacer(minLength: UfuqTheme.compactSpacing)
                        savedLinkButton
                    }

                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        resultsCountLabel
                        savedLinkButton
                    }
                }
                .padding(.top, 4)

                // 6. Programme Button (Opens Figma "Choose programme area" Card)
                Button {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        showProgrammePicker = true
                    }
                } label: {
                    HStack {
                        Text(selectedProgramme == "All" ? "Programme · All" : "Programme · \(selectedProgramme)")
                            .font(.subheadline)
                            .foregroundStyle(selectedProgramme == "All" ? UfuqTheme.ink : UfuqTheme.action)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                            .strokeBorder(
                                selectedProgramme == "All" ? UfuqTheme.border : UfuqTheme.action,
                                lineWidth: 1
                            )
                    }
                }
                .buttonStyle(.plain)

                // 7. Opportunity Cards Grid (Adaptive for iPhone & iPad)
                if filteredOpportunities.isEmpty {
                    ContentUnavailableView {
                        Label(opportunities.isEmpty ? "No opportunities to show yet" : "No matching opportunities", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text(opportunities.isEmpty ? "Published opportunities will appear here." : "Try clearing your filters or searching with different keywords.")
                    } actions: {
                        if hasActiveFilters {
                            Button("Reset filters") {
                                withAnimation {
                                    resetFilters()
                                }
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                        }
                    }
                    .padding(.vertical, 32)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(filteredOpportunities) { opp in
                            FigmaOpportunityCard(opportunity: opp, savedStore: savedStore)
                        }
                    }
                }
                // 8. Horizon Queue Bottom Banner
                NavigationLink {
                    SavedView()
                } label: {
                    HStack {
                        Text("View your saved opportunities")
                            .font(.subheadline)
                            .foregroundStyle(UfuqTheme.ink)
                        Spacer()
                        HStack(spacing: 4) {
                            Text("Review")
                            Image(systemName: "arrow.right")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                            .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, UfuqTheme.compactSpacing)
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.bottom, 32)
        }
        .background(UfuqAtmosphereBackground())
        .task { await store.load() }
        .task { await savedStore.load() }
        .refreshable {
            await store.load()
            await savedStore.load()
        }
        .onAppear {
            if didAppear {
                Task { await savedStore.load() }
            } else {
                didAppear = true
            }
        }
        .fullScreenCover(isPresented: $showProgrammePicker) {
            ProgrammePickerSheet(selectedProgramme: $selectedProgramme)
                .presentationBackground(.clear)
        }
        .navigationTitle("Explore")
        .toolbar(.visible, for: .tabBar)
    }
}

// MARK: - Atmosphere Background (Top Purple Fading Down)
struct UfuqAtmosphereBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            UfuqTheme.background

            LinearGradient(
                colors: [
                    UfuqTheme.accent.opacity(colorScheme == .dark ? 0.24 : 0.28),
                    UfuqTheme.accent.opacity(colorScheme == .dark ? 0.08 : 0.10),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - 2. AI Orbit Radar Card Component
struct AIOrbitRadarCard: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("AI Orbit Radar")
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Spacer()
                Text("No recommendations yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ZStack {
                RadarArcShape()
                    .stroke(UfuqTheme.border, lineWidth: 1.5)

                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height

                    Circle()
                        .fill(UfuqTheme.gold)
                        .frame(width: 12, height: 12)
                        .shadow(color: UfuqTheme.gold.opacity(0.6), radius: 6)
                        .position(x: w * 0.36, y: h * 0.42)

                    Circle()
                        .fill(UfuqTheme.accent)
                        .frame(width: 12, height: 12)
                        .shadow(color: UfuqTheme.accent.opacity(0.6), radius: 6)
                        .position(x: w * 0.64, y: h * 0.50)
                }
            }
            .frame(height: 110)
            .clipped()

            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Circle().fill(UfuqTheme.gold).frame(width: 8, height: 8)
                    Text("Mobile placement")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.ink)
                }

                HStack(spacing: 6) {
                    Circle().fill(UfuqTheme.accent).frame(width: 8, height: 8)
                    Text("Game Lab project")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.ink)
                }
            }

            Text("Based on your skills and interests · See matches →")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(UfuqTheme.spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                UfuqTheme.surface
                LinearGradient(
                    colors: [
                        UfuqTheme.accent.opacity(colorScheme == .dark ? 0.26 : 0.30),
                        UfuqTheme.accent.opacity(colorScheme == .dark ? 0.05 : 0.06)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

struct RadarArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.maxY)
        let maxRadius = min(rect.width * 0.47, rect.height * 0.95)
        let radii: [CGFloat] = [maxRadius * 0.40, maxRadius * 0.68, maxRadius * 0.96]

        for r in radii {
            path.addArc(
                center: center,
                radius: r,
                startAngle: .degrees(180),
                endAngle: .degrees(0),
                clockwise: false
            )
        }
        return path
    }
}// MARK: - 3. Figma Opportunity Card
struct FigmaOpportunityCard: View {
    let opportunity: Opportunity
        let savedStore: SavedOpportunitiesStore

        private var isSaved: Bool { savedStore.isSaved(opportunity.id) }

    private var requirementsText: String {
        [opportunity.eligibility, opportunity.cvRequired ? "CV required" : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var skillsText: String {
        opportunity.skillClusters.map(\.rawValue).joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(opportunity.cardCategoryLabel)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Spacer()

                Button {
                    Task { await savedStore.toggle(opportunity.id) }
                } label: {
                    Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSaved ? UfuqTheme.action : .secondary)
                        .padding(8)
                        .background(
                            isSaved ? UfuqTheme.action.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: UfuqTheme.compactSpacing)
                        )
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(savedStore.busyIDs.contains(opportunity.id))
                .accessibilityLabel(isSaved ? "Remove from saved" : "Save opportunity")            }

            HStack(spacing: UfuqTheme.compactSpacing) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.caption2)
                    Text("Profile fit")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(UfuqTheme.action)

                Text(skillsText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(opportunity.title)
                .font(.title3.bold())
                .foregroundStyle(UfuqTheme.ink)
                .lineLimit(2)

            OpportunityPhotoBanner(opportunity: opportunity, height: 150, cornerRadius: 14)

            VStack(alignment: .leading, spacing: 3) {
                Text(opportunity.organizationName)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(opportunity.durationAndModeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(requirementsText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)

            HStack {
                Text(opportunity.closingDateShortText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                NavigationLink {
                    OpportunityDetailView(opportunity: opportunity, savedStore: savedStore)
                } label: {
                    HStack(spacing: 4) {
                        Text("View details")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.onAction)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(UfuqTheme.action, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(UfuqTheme.spacing)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
    }
}

// MARK: - Shared Photo Banner
struct OpportunityPhotoBanner: View {    let opportunity: Opportunity
    let height: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        if let url = opportunity.coverPhotoURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(height: height)
                        .frame(maxWidth: .infinity)
                        .clipped()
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

// MARK: - 4. Figma Opportunity Detail View
struct OpportunityDetailView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    let opportunity: Opportunity
    var savedStore: SavedOpportunitiesStore?

    var body: some View {
        if let account = authentication.account {
            LiveOpportunityDetail(
                account: account, opportunity: opportunity, savedStore: savedStore
            )
            .id(account.id)
        }
    }
}

private struct LiveOpportunityDetail: View {
    @State private var store: LiveApplications
    @State private var loaded = false
    let opportunity: Opportunity
    let savedStore: SavedOpportunitiesStore?

    init(account: UserAccount, opportunity: Opportunity, savedStore: SavedOpportunitiesStore?) {
        _store = State(initialValue: LiveApplications(account: account))
        self.opportunity = opportunity
        self.savedStore = savedStore
    }

    private var isSaved: Bool { savedStore?.isSaved(opportunity.id) ?? false }

    private var roleSummaryText: String { opportunity.description }
    private var focusAreas: [String] { opportunity.skillClusters.map(\.rawValue) }
    private var keyDeliverables: [String] { ["Deliverables will be confirmed with your supervisor."] }
    private var applyButtonLabel: String {
        guard let application = store.application(for: opportunity.id) else { return "Apply for placement" }
        if application.offer != nil { return "View offer" }
        return application.status == .draft ? "Apply for placement" : "Review application"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                
                // Card 1: Hero Photo + Header Info
                VStack(alignment: .leading, spacing: 0) {
                    OpportunityPhotoBanner(opportunity: opportunity, height: 185, cornerRadius: 0)

                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        Text(opportunity.detailCategoryLabel)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(UfuqTheme.action)

                        Text(opportunity.title)
                            .font(.title2.bold())
                            .foregroundStyle(UfuqTheme.ink)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(opportunity.organizationName == "Bahrain Polytechnic"
                                 ? "Bahrain Polytechnic"
                                 : "\(opportunity.organizationName) · Bahrain Polytechnic")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Text(opportunity.durationAndModeText)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Text([opportunity.capacity.map { "\($0) places" }, opportunity.closingDateFullText].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 2)
                    }
                    .padding(UfuqTheme.spacing)
                }
                .background(UfuqTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
                .overlay {
                    RoundedRectangle(cornerRadius: UfuqTheme.radius)
                        .strokeBorder(UfuqTheme.border, lineWidth: 1)
                        .allowsHitTesting(false)
                }

                // Card 2: Role overview + Focus areas
                UfuqCard {
                    Label {
                        Text("Role Overview")
                            .font(.headline)
                            .foregroundStyle(UfuqTheme.ink)
                    } icon: {
                        Image(systemName: "briefcase")
                            .foregroundStyle(UfuqTheme.action)
                    }

                    Text(roleSummaryText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text("Focus Areas")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(UfuqTheme.action)
                        .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(focusAreas, id: \.self) { area in
                            Text("• \(area)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // Card 3: Academic credit & supervision + Key deliverables
                UfuqCard {
                    Label {
                        Text("Academic Credit & Supervision")
                            .font(.headline)
                            .foregroundStyle(UfuqTheme.ink)
                    } icon: {
                        Image(systemName: "graduationcap")
                            .foregroundStyle(UfuqTheme.action)
                    }

                    Text("Confirm supervision details with the placement provider.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.ink)

                    Text("Credit and workload are confirmed by Bahrain Polytechnic.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text("Key Deliverables")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(UfuqTheme.action)
                        .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(keyDeliverables, id: \.self) { deliverable in
                            Text(deliverable)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(UfuqTheme.spacing)
        }
        .background(UfuqAtmosphereBackground())
        .navigationTitle("Opportunity Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Button {
                    Task { await savedStore?.toggle(opportunity.id) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                        Text(isSaved ? "Saved" : "Save")
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .frame(minHeight: 48)
                    .background(UfuqTheme.surface, in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    }
                    .foregroundStyle(isSaved ? UfuqTheme.action : UfuqTheme.ink)
                }
                .buttonStyle(.plain)
                .disabled(savedStore == nil || (savedStore?.busyIDs.contains(opportunity.id) ?? false))
                .accessibilityLabel(isSaved ? "Remove from saved" : "Save opportunity")

                applicationAction
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.vertical, 10)
            .background(UfuqTheme.background)
            .overlay(alignment: .top) { Divider() }
        }
        .task { await load() }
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
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityHint(reason)
            } else {
                ProgressView().accessibilityLabel(reason)
            }
        } else if loaded {
            NavigationLink {
                LiveApplicationForm(store: store, opportunity: opportunity)
            } label: {
                HStack(spacing: 6) {
                    Text(applyButtonLabel)
                    Image(systemName: "arrow.right").accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
        } else if store.error != nil {
            Button {
                Task { await load() }
            } label: {
                Text("Retry loading application").frame(maxWidth: .infinity)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
        } else {
            ProgressView("Loading application…")
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
    }

    private func load() async {
        await store.load()
        loaded = store.error == nil
    }
}
