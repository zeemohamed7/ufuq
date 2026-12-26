import SwiftUI
import UfuqModels

struct RecommendationsView: View {
    let profile: StudentProfile?
    @State private var model: RecommendationsViewModel
    @State private var question: Question?

    private enum Question { case gaps, why }

    init(account: UserAccount, profile: StudentProfile?) {
        self.profile = profile
        _model = State(initialValue: RecommendationsViewModel(account: account))
    }

    var body: some View {
        WorkspacePage(title: "Recommendations") {
            advisorCard
            content
        }
        .task { await model.load(profile: profile) }
    }

    // MARK: - Advisor card (three chips from the profile)

    private var advisorCard: some View {
        UfuqCard {
            Label("Ufuq Advisor", systemImage: "sparkles").font(.headline)
            Text("Suggestions based on the interests, skills and goal saved in your profile.")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: UfuqTheme.compactSpacing) {
                    chip(profile?.interests.first.map(RecommendationMatcher.displayInterest) ?? "No interests yet")
                    chip(profile?.skills.first?.displayName ?? "No skills yet")
                    chip(profile?.developmentGoal?.displayName ?? "No growth area yet")
                }
            }
            Text("Matching is rule-based and runs on your device. Nothing is sent to an AI service.")
                .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private func chip(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(UfuqTheme.accent.opacity(0.18), in: Capsule())
            .overlay { Capsule().strokeBorder(UfuqTheme.border) }
    }

    // MARK: - States

    @ViewBuilder
    private var content: some View {
        if profile == nil {
            infoCard("Profile not set up yet", symbol: "person.crop.circle.badge.questionmark",
                     text: "Your student profile has not been created yet.")
        } else if profile?.recommendationConsent != true {
            infoCard("Recommendations are off", symbol: "hand.raised",
                     text: "Turn on “Use my profile for recommendations” in Edit profile & CV to see matches.")
        } else {
            switch model.state {
            case .loading:
                UfuqLoadingView("Finding matches…").frame(maxWidth: .infinity)
            case .failed(let message):
                UfuqCard {
                    Label("Unable to load recommendations", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(message).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    Button("Retry") { Task { await model.load(profile: profile) } }
                        .buttonStyle(WorkspaceActionStyle())
                }
            case .loaded:
                matchesContent
            }
        }
    }

    @ViewBuilder
    private var matchesContent: some View {
        if let top = model.matches.first, let opportunity = model.opportunity(for: top) {
            HStack(spacing: UfuqTheme.compactSpacing) {
                Button {
                    question = .gaps
                } label: {
                    Text("What are my skill gaps?").frame(maxHeight: .infinity)
                }
                .buttonStyle(WorkspaceActionStyle())
                Button {
                    question = .why
                } label: {
                    Text("Why this match?").frame(maxHeight: .infinity)
                }
                .buttonStyle(WorkspaceActionStyle())
            }
            .fixedSize(horizontal: false, vertical: true)
            if let question {
                answerCard(question, top: top, opportunity: opportunity)
            }
            WorkspaceSection(title: "Top recommended") {
                matchCard(top, opportunity)
            }
            let others = Array(model.matches.dropFirst())
            if !others.isEmpty {
                WorkspaceSection(title: "More matches") {
                    ForEach(others) { match in
                        if let other = model.opportunity(for: match) {
                            matchCard(match, other)
                        }
                    }
                }
            }
        } else {
            infoCard("No recommendations yet", symbol: "sparkles",
                     text: "Add skills, interests or a development goal to your profile, or check back when new opportunities are published.")
        }
    }

    // MARK: - Cards

    private func matchCard(_ match: RecommendationMatch, _ opportunity: Opportunity) -> some View {
        UfuqCard {
            Text(opportunity.title).font(.headline)
            Text("\(opportunity.organizationName) · \(opportunity.location)")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            Text("Why your profile stands out")
                .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.secondaryText)
            ForEach(match.reasons, id: \.self) { reason in
                Label(reason, systemImage: "checkmark.circle").font(.subheadline)
            }
            if let deadline = opportunity.applicationDeadline {
                Text("Apply by \(deadline.formatted(date: .abbreviated, time: .omitted))")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }

    @ViewBuilder
    private func answerCard(_ question: Question, top: RecommendationMatch,
                            opportunity: Opportunity) -> some View {
        switch question {
        case .gaps: gapsCard(top: top, opportunity: opportunity)
        case .why: whyCard(top: top, opportunity: opportunity)
        }
    }

    private func gapsCard(top: RecommendationMatch, opportunity: Opportunity) -> some View {
        let gaps = model.gaps(for: top)
        return UfuqCard {
            Text("Skill gaps for \(opportunity.title)").font(.headline)
            if gaps.isEmpty {
                Text("Your saved skills already cover every skill area this opportunity lists.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            } else {
                Text("This opportunity lists skill areas that are not in your profile: \(gaps.map(\.displayName).joined(separator: ", ")). Only add them if you have real evidence for them.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }

    private func whyCard(top: RecommendationMatch, opportunity: Opportunity) -> some View {
        UfuqCard {
            Text("Why \(opportunity.title)?").font(.headline)
            Text("It scored \(top.score) points, the highest of your matches.")
                .font(.subheadline)
            Text("Each matching skill area adds \(RecommendationMatcher.skillPoints) points, your development goal adds \(RecommendationMatcher.goalPoints), and each matching interest adds \(RecommendationMatcher.interestPoints) (up to \(RecommendationMatcher.maximumInterestMatches) interests). The reasons are listed below.")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
        }
    }
    

    private func infoCard(_ title: String, symbol: String, text: String) -> some View {
        UfuqCard {
            Label(title, systemImage: symbol).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
        }
    }
}
