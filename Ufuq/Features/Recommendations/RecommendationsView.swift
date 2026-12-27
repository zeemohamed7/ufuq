import SwiftUI
import UfuqModels

struct RecommendationsView: View {
    let profile: StudentProfile?
    @State private var model: RecommendationsViewModel
    @State private var savedStore: SavedOpportunitiesStore
    @State private var selectedID: String?

    init(account: UserAccount, profile: StudentProfile?) {
        self.profile = profile
        _model = State(initialValue: RecommendationsViewModel(account: account))
        _savedStore = State(initialValue: SavedOpportunitiesStore(userID: account.id))
    }

    var body: some View {
        WorkspacePage(title: "Recommendations") {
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
        .task { await reload() }
        .refreshable { await reload() }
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
        ].compactMap { $0 }
        return UfuqGlassCard {
            Label("Ufuq Advisor", systemImage: "sparkles")
                .font(.headline).foregroundStyle(UfuqTheme.action)
            if !highlights.isEmpty {
                Text(highlights.joined(separator: " · ")).font(.subheadline)
            }
            DisclosureGroup("How matches are ranked") {
                Text("Matching runs on your device. Each matching skill adds \(RecommendationMatcher.skillPoints) points, your development goal adds \(RecommendationMatcher.goalPoints), and each matching interest adds \(RecommendationMatcher.interestPoints) for up to \(RecommendationMatcher.maximumInterestMatches) interests. No profile data goes to an AI service.")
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
                }
                if model.matches.count > 1 {
                    WorkspaceSection(title: "More matches") {
                        ForEach(model.matches.dropFirst()) { match in
                            listing(match)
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
                        Text("\(match.score) pts").foregroundStyle(UfuqTheme.action)
                    }
                }
                .font(.subheadline).tint(UfuqTheme.action)
            }
        }
    }
}
