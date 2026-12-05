import SwiftUI
import UfuqModels

// MARK: - Filter Enum
enum DiscoveryCategoryFilter: String, CaseIterable {
    case all = "All"
    case clp = "CLP"
    case projects = "Projects"
}

// MARK: - Shared Photo & Metadata Helpers for Discovery
private extension Opportunity {
    var coverPhotoURL: URL? {
        if type == .clp || id == "demo-mobile" {
            return URL(string: "https://images.unsplash.com/photo-1531403009284-440f080d1e12?w=800&auto=format&fit=crop&q=80")
        } else if type == .gameLab || id == "demo-game" {
            return URL(string: "https://images.unsplash.com/photo-1542751371-adc38448a05e?w=800&auto=format&fit=crop&q=80")
        } else {
            return URL(string: "https://images.unsplash.com/photo-1523240795612-9a054b0db644?w=800&auto=format&fit=crop&q=80")
        }
    }

    var cardCategoryLabel: String {
        switch type {
        case .clp, .internship:
            return "PLACEMENT · CLP"
        case .capstone, .gameLab:
            return "CAPSTONE PROJECT"
        case .research, .academicProject:
            return "RESEARCH PROJECT"
        default:
            return "OPPORTUNITY"
        }
    }

    var detailCategoryLabel: String {
        switch type {
        case .clp, .internship:
            return "INDUSTRY PLACEMENT · CLP"
        case .capstone, .gameLab:
            return "CAPSTONE PROJECT · GAME LAB"
        case .research, .academicProject:
            return "ACADEMIC RESEARCH PROJECT"
        default:
            return "OPPORTUNITY"
        }
    }

    var durationAndModeText: String {
        let weeks = type == .clp ? "12 weeks" : "8 weeks"
        let mode = arrangement == .hybrid ? "Hybrid, Manama" : "On campus"
        return "\(weeks) · \(mode)"
    }

    var closingDateShortText: String {
        type == .clp ? "Closes 28 Oct" : "Closes 30 Oct"
    }

    var closingDateFullText: String {
        type == .clp ? "Applications close 28 Oct" : "Applications close 30 Oct"
    }
}

// MARK: - 1. Main Explore Screen
struct DiscoveryView: View {
    @Environment(DemoSession.self) private var session
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var searchText = ""
    @State private var selectedCategory: DiscoveryCategoryFilter = .all
    @State private var selectedLocation = "All"
    @State private var sortByClosingSoon = false
    @State private var selectedProgramme = "All"
    @State private var showProgrammePicker = false

    // Adaptive grid columns: 1 column on iPhone, 2 columns on iPad
    private var gridColumns: [GridItem] {
        if horizontalSizeClass == .regular {
            return [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
        } else {
            return [GridItem(.flexible())]
        }
    }

    private var hasActiveFilters: Bool {
        !searchText.isEmpty || selectedCategory != .all || selectedLocation != "All" || sortByClosingSoon || selectedProgramme != "All"
    }

    private func resetFilters() {
        searchText = ""
        selectedCategory = .all
        selectedLocation = "All"
        sortByClosingSoon = false
        selectedProgramme = "All"
    }

    private var filteredOpportunities: [Opportunity] {
        SampleData.opportunities.filter { opp in
            let matchesSearch = searchText.isEmpty ||
                opp.title.localizedCaseInsensitiveContains(searchText) ||
                opp.organizationName.localizedCaseInsensitiveContains(searchText) ||
                opp.skillClusters.contains { $0.rawValue.localizedCaseInsensitiveContains(searchText) }

            let matchesCategory: Bool
            switch selectedCategory {
            case .all:
                matchesCategory = true
            case .clp:
                matchesCategory = opp.type == .clp || opp.type == .internship
            case .projects:
                matchesCategory = opp.type == .academicProject || opp.type == .capstone || opp.type == .gameLab || opp.type == .research
            }

            let matchesLocation: Bool
            switch selectedLocation {
            case "Manama":
                matchesLocation = opp.type == .clp || opp.arrangement == .hybrid && opp.organizationName != "Bahrain Polytechnic"
            case "On campus":
                matchesLocation = opp.organizationName == "Bahrain Polytechnic" || opp.arrangement == .onsite
            case "Remote":
                matchesLocation = opp.arrangement == .remote
            default:
                matchesLocation = true
            }

            let matchesClosingSoon = !sortByClosingSoon || opp.type == .clp || opp.type == .gameLab

            let matchesProgramme: Bool
            switch selectedProgramme {
            case "ICT":
                matchesProgramme = opp.skillClusters.contains(.technology) || opp.type == .clp || opp.type == .gameLab
            case "Business":
                matchesProgramme = opp.type == .research
            case "Engineering":
                matchesProgramme = opp.type == .research || opp.type == .academicProject
            case "Logistics", "Creative Media":
                matchesProgramme = false
            default:
                matchesProgramme = true
            }
            return matchesSearch && matchesCategory && matchesLocation && matchesClosingSoon && matchesProgramme
        }
    }
    var body: some View {
        ScrollView {
            VStack(spacing: UfuqTheme.spacing) {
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

                // 3. Primary Filter Pills (All / CLP / Projects in one container)
                HStack(spacing: 4) {
                    ForEach(DiscoveryCategoryFilter.allCases, id: \.self) { category in
                        let isSelected = (selectedCategory == category)
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedCategory = category
                            }
                        } label: {
                            Text(category.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? UfuqTheme.ink : .secondary)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 38)
                                .background(
                                    isSelected ? UfuqTheme.accent.opacity(0.22) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(UfuqTheme.border, lineWidth: 1)
                        .allowsHitTesting(false)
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
                HStack {
                    Text("\(filteredOpportunities.count) opportunities")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    NavigationLink {
                        SavedView()
                    } label: {
                        Text("Saved (\(session.savedOpportunityIDs.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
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
                        Label("No matching opportunities", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("Try clearing your filters or searching with different keywords.")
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
                            FigmaOpportunityCard(opportunity: opp)
                        }
                    }
                }
                // 8. Horizon Queue Bottom Banner
                NavigationLink {
                    SavedView()
                } label: {
                    HStack {
                        Text("\(session.savedOpportunityIDs.count) saved in your Horizon queue")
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
        .fullScreenCover(isPresented: $showProgrammePicker) {
            ProgrammePickerSheet(selectedProgramme: $selectedProgramme)
                .presentationBackground(.clear)
        }
        
        .navigationTitle("Explore")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ProfileView()
                } label: {
                    ZStack {
                        Circle()
                            .fill(UfuqTheme.action)
                            .frame(width: 28, height: 28)

                        Text("NA")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(UfuqTheme.onAction)
                    }
                }
            }
            
        }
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
                Text("2 pathways")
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
    @Environment(DemoSession.self) private var session
    let opportunity: Opportunity

    private var isSaved: Bool {
        session.savedOpportunityIDs.contains(opportunity.id)
    }

    private var requirementsText: String {
        opportunity.type == .clp ? "ICT students · CV required" : "UI design · Programming"
    }

    private var skillsText: String {
        opportunity.type == .clp ? "Technology · Teamwork" : "UI design · Programming"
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
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                        if isSaved {
                            session.savedOpportunityIDs.remove(opportunity.id)
                        } else {
                            session.savedOpportunityIDs.insert(opportunity.id)
                        }
                    }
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
                .accessibilityLabel(isSaved ? "Remove from saved" : "Save opportunity")
            }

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
                    OpportunityDetailView(opportunity: opportunity)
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
private struct OpportunityPhotoBanner: View {
    let opportunity: Opportunity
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

            Image(systemName: opportunity.type == .clp ? "desktopcomputer" : "gamecontroller.fill")
                .font(.title)
                .foregroundStyle(UfuqTheme.onAction.opacity(0.9))
                .padding(14)
        }
    }
}

// MARK: - 4. Figma Opportunity Detail View
struct OpportunityDetailView: View {
    @Environment(DemoSession.self) private var session
    let opportunity: Opportunity

    private var isSaved: Bool {
        session.savedOpportunityIDs.contains(opportunity.id)
    }

    private var roleSummaryText: String {
        if opportunity.type == .clp {
            return "Build a mobile feature with a supervised product team, from planning and interface design to development and testing."
        }
        return opportunity.description
    }

    private var focusAreas: [String] {
        if opportunity.type == .clp {
            return [
                "Prototype an interface",
                "Implement and test a mobile feature",
                "Present progress in weekly meetings"
            ]
        } else if opportunity.type == .gameLab {
            return [
                "Design interactive game UI flows",
                "Implement gameplay prototypes in sprints",
                "Conduct playtesting and polish sessions"
            ]
        } else {
            return [
                "Evaluate campus accessibility requirements",
                "Prototype assistive student workflows",
                "Document findings with faculty supervisors"
            ]
        }
    }

    private var keyDeliverables: [String] {
        if opportunity.type == .clp {
            return [
                "Interface prototype and tested feature",
                "Weekly progress updates",
                "Final report and placement sign-off"
            ]
        } else {
            return [
                "Project proposal and sprint plan",
                "Biweekly supervisor reflection logs",
                "Final demo and technical handover"
            ]
        }
    }

    private var applyButtonLabel: String {
        opportunity.type == .clp ? "Apply for placement" : "Apply for project"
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

                            Text("\(opportunity.capacity ?? 2) places · \(opportunity.closingDateFullText)")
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
                        Text("Role overview")
                            .font(.headline)
                            .foregroundStyle(UfuqTheme.ink)
                    } icon: {
                        Image(systemName: "briefcase")
                            .foregroundStyle(UfuqTheme.action)
                    }

                    Text(roleSummaryText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text("FOCUS AREAS")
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
                        Text("Academic credit & supervision")
                            .font(.headline)
                            .foregroundStyle(UfuqTheme.ink)
                    } icon: {
                        Image(systemName: "graduationcap")
                            .foregroundStyle(UfuqTheme.action)
                    }

                    Text("Dr House · Weekly check-in")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.ink)

                    Text("Credit and workload are confirmed by Bahrain Polytechnic.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text("KEY DELIVERABLES")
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
        .background(UfuqAtmosphereBackground())        .navigationTitle("Opportunity details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                        if isSaved {
                            session.savedOpportunityIDs.remove(opportunity.id)
                        } else {
                            session.savedOpportunityIDs.insert(opportunity.id)
                        }
                    }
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
                .accessibilityValue(isSaved ? "Saved" : "Not saved")

                NavigationLink {
                    ApplicationsView()
                } label: {
                    HStack(spacing: 6) {
                        Text(applyButtonLabel)
                        Image(systemName: "arrow.right")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.vertical, UfuqTheme.contentSpacing)
            .background(.ultraThinMaterial)
        }
    }
}
