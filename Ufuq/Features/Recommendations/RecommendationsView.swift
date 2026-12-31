import SwiftUI
import UfuqModels

struct RecommendationsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let profileViewModel: ProfileViewModel
    let loadsProfileOnAppear: Bool
    @State private var model: RecommendationsViewModel
    @State private var savedStore: SavedOpportunitiesStore
    @State private var selectedID: String?

    private var profile: StudentProfile? { profileViewModel.profile }

    init(profileViewModel: ProfileViewModel) {
        self.profileViewModel = profileViewModel
        loadsProfileOnAppear = false
        _model = State(initialValue: RecommendationsViewModel(account: profileViewModel.account))
        _savedStore = State(initialValue: SavedOpportunitiesStore(userID: profileViewModel.account.id))
    }

    init(account: UserAccount) {
        let profileViewModel = ProfileViewModel(account: account)
        self.profileViewModel = profileViewModel
        loadsProfileOnAppear = true
        _model = State(initialValue: RecommendationsViewModel(account: account))
        _savedStore = State(initialValue: SavedOpportunitiesStore(userID: account.id))
    }

    var body: some View {
        WorkspacePage(title: "Recommendations") {
            switch profileViewModel.state {
            case .loading:
                UfuqPageLoadingView("Loading your profile…")
            case .failed:
                ContentUnavailableView("Unable to load your profile", systemImage: "exclamationmark.triangle",
                    description: Text("Check your connection and try again."))
                Button("Retry") { Task { await profileViewModel.load() } }
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
            case .loaded:
                if let profile {
                    if profile.recommendationConsent {
                        advisor(profile)
                        content
                    } else {
                        ContentUnavailableView("Recommendations are off", systemImage: "hand.raised",
                            description: Text("Turn on “Use my profile for recommendations” in Edit profile & CV to see matches."))
                    }
                } else {
                    ContentUnavailableView("Profile not set up yet", systemImage: "person.crop.circle.badge.questionmark",
                        description: Text("Set up your student profile to see recommendations."))
                }
            }
        }
        .task {
            if loadsProfileOnAppear { await profileViewModel.load() }
        }
        .task(id: profileViewModel.state) {
            guard case .loaded = profileViewModel.state else { return }
            await reload()
        }
        .refreshable {
            await profileViewModel.load()
            guard case .loaded = profileViewModel.state else { return }
            await reload()
        }
        .navigationDestination(item: $selectedID) { id in
            if let match = model.matches.first(where: { $0.id == id }),
               let opportunity = model.opportunity(for: match) {
                OpportunityDetailView(opportunity: opportunity, savedStore: savedStore)
            }
        }
    }

    private func reload() async {
        guard profile?.recommendationConsent == true, savedStore.busyIDs.isEmpty,
              !savedStore.loading else { return }
        async let bookmarks: Void = savedStore.load()
        await model.load(profile: profile)
        await bookmarks
    }

    private func advisor(_ profile: StudentProfile) -> some View {
        let highlights = [
            profile.interests.first.map(RecommendationMatcher.displayInterest),
            profile.skills.first?.displayName,
            profile.developmentGoal?.displayName
        ].compactMap { $0 }.reduce(into: [String]()) { unique, item in
            // A skill and a development goal can share a name; show it once.
            if !unique.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
                unique.append(item)
            }
        }
        return UfuqGlassCard {
            Label("Ufuq Advisor", systemImage: "sparkles")
                .font(.headline).foregroundStyle(UfuqTheme.action)
            if !highlights.isEmpty {
                Text(highlights.joined(separator: " · ")).font(.subheadline)
            }
            aiStatusLine
            DisclosureGroup("How matches are ranked") {
                Text("Matching runs on your device. Each matching skill adds \(RecommendationMatcher.skillPoints) points, your development goal adds \(RecommendationMatcher.goalPoints), and each matching interest adds \(RecommendationMatcher.interestPoints) for up to \(RecommendationMatcher.maximumInterestMatches) interests. Each skill a listing asks for that is found in your CV text adds \(CVEvidenceMatcher.pointsPerSkill) more points, up to \(CVEvidenceMatcher.maximumSkills) skills. Apple's on-device AI reads the listing, but a skill only counts when the same words really appear in your CV. No profile data goes to an AI service.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline.weight(.medium)).tint(UfuqTheme.action)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            UfuqLoadingView("Finding matches…").frame(maxWidth: .infinity)
        case .failed(let message):
            UfuqGlassCard {
                Label("Unable to load recommendations", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(message).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                Button("Retry") { Task { await reload() } }
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
            }
        case .loaded:
            if let top = model.matches.first {
                if let error = savedStore.errorMessage {
                    Text(error).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                    Button("Retry bookmarks") { Task { await savedStore.load() } }
                        .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
                }
                WorkspaceSection(title: "Top match") {
                    listing(top)
                        .overlay { LightSweep().clipShape(RoundedRectangle(cornerRadius: UfuqTheme.radius)) }
                }
                if model.matches.count > 1 {
                    WorkspaceSection(title: "More matches") {
                        let width: GridItem.Size = typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 290)
                        LazyVGrid(columns: [GridItem(width, spacing: UfuqTheme.contentSpacing, alignment: .top)],
                                  spacing: UfuqTheme.contentSpacing) {
                            ForEach(model.matches.dropFirst()) { match in
                                listing(match)
                            }
                        }
                    }
                }
            } else {
                ContentUnavailableView("No recommendations yet", systemImage: "sparkles",
                    description: Text("Add skills, interests or a development goal to your profile, or check back when new opportunities are published."))
            }
        }
    }

    @ViewBuilder private func listing(_ match: RecommendationMatch) -> some View {
        if let opportunity = model.opportunity(for: match) {
            OpportunityListingCard(opportunity: opportunity, savedStore: savedStore, selectedID: $selectedID) {
                Divider()
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        ForEach(match.reasons, id: \.self) { reason in
                            Label(reason, systemImage: "checkmark.circle")
                        }
                        evidenceBlock(for: match)
                        if !opportunity.skillClusters.isEmpty {
                            let gaps = model.gaps(for: match)
                            Text("Skill gaps").fontWeight(.semibold)
                            Text(gaps.isEmpty ? "Your profile covers all the listed skills." :
                                 "Missing from your profile: " + gaps.map(\.displayName).joined(separator: ", "))
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, UfuqTheme.compactSpacing)
                } label: {
                    HStack {
                        Text("Why this match?").fontWeight(.semibold)
                        Spacer()
                        Text("\(model.totalScore(for: match)) pts").foregroundStyle(UfuqTheme.action)
                    }
                }
                .font(.subheadline).tint(UfuqTheme.action)
            }
        }
    }

    // MARK: - CV analysis (on-device AI)

    @ViewBuilder private var aiStatusLine: some View {
        switch model.aiStatus {
        case .analysing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Reading your CV on this device…")
            }
            .font(.footnote).foregroundStyle(.secondary)
        case .done:
            Label("Matched using your profile and CV", systemImage: "checkmark.seal")
                .font(.footnote).foregroundStyle(.secondary)
        case .noCV:
            Label("Upload a CV with selectable text for CV matching", systemImage: "doc.badge.plus")
                .font(.footnote).foregroundStyle(.secondary)
        case .unavailable:
            Label("Profile-based matches only", systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder private func evidenceBlock(for match: RecommendationMatch) -> some View {
        if let result = model.evidence[match.opportunityID] {
            if !result.verified.isEmpty {
                Text("In your CV").fontWeight(.semibold)
                ChipFlowLayout(spacing: 6) {
                    ForEach(result.verified, id: \.requirement) { item in
                        evidenceChip(RecommendationMatcher.displayInterest(item.requirement),
                                     symbol: "doc.text", tint: UfuqTheme.success, dashed: false)
                    }
                }
                ForEach(result.verified, id: \.requirement) { item in
                    Text("\(RecommendationMatcher.displayInterest(item.requirement)): “\(item.cvLine)”")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !result.missing.isEmpty {
                Text("Not found in your CV").fontWeight(.semibold)
                ChipFlowLayout(spacing: 6) {
                    ForEach(Array(result.missing.prefix(4)), id: \.self) { skill in
                        evidenceChip(RecommendationMatcher.displayInterest(skill),
                                     symbol: nil, tint: .secondary, dashed: true)
                    }
                }
                Text("No matching words were found. Add the skill to your CV if you have it.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func evidenceChip(_ text: String, symbol: String?, tint: Color, dashed: Bool) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.caption2.weight(.bold)) }
            Text(text).font(.footnote.weight(.medium)).lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(tint.opacity(dashed ? 0 : 0.14), in: Capsule())
        .overlay {
            Capsule().strokeBorder(tint.opacity(dashed ? 0.5 : 0),
                                   style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 3] : []))
        }
    }
}

// MARK: - Wrapping layout for chips

struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            if x + size.width > maxWidth, x > 0 {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
