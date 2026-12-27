import SwiftUI
import UfuqModels

struct RecommendationsView: View {
    let profile: StudentProfile?
    @State private var model: RecommendationsViewModel
    @State private var showingHowItWorks = false

    init(account: UserAccount, profile: StudentProfile?) {
        self.profile = profile
        _model = State(initialValue: RecommendationsViewModel(account: account))
    }

    var body: some View {
        WorkspacePage(title: "Recommendations") {
            header
            content
        }
        .task { await model.load(profile: profile) }
        .sheet(isPresented: $showingHowItWorks) { howItWorksSheet }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(UfuqTheme.action)
            VStack(alignment: .leading, spacing: 2) {
                Text("Picked for you").font(.headline)
                statusLine
            }
            Spacer()
            Button { showingHowItWorks = true } label: {
                Image(systemName: "info.circle").font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("How matching works")
        }
        .foregroundStyle(UfuqTheme.ink)
    }

    @ViewBuilder
    private var statusLine: some View {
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
            Text("Based on your profile").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var howItWorksSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How matching works").font(.title3.bold())
            Label("Your skills, interests and growth area earn points when they fit a listing.",
                  systemImage: "person.crop.circle")
            Label("Apple's on-device AI reads each listing and picks out the skills it asks for.",
                  systemImage: "sparkles")
            Label("A skill only counts if the same words really appear in your CV. The line is shown as evidence.",
                  systemImage: "checkmark.shield")
            Label("Everything runs on your device. Nothing is sent to an AI service.",
                  systemImage: "lock")
            Text("“Not found in your CV” means no matching words were found, not that you lack the skill. Add it to your CV if you have it.")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .font(.subheadline)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.background)
        .presentationDetents([.medium])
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
                    Text(message).font(.subheadline).foregroundStyle(.secondary)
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
            WorkspaceSection(title: "Top match") {
                MatchCard(model: model, match: top, opportunity: opportunity, featured: true)
            }
            let others = Array(model.matches.dropFirst())
            if !others.isEmpty {
                WorkspaceSection(title: "More matches") {
                    ForEach(others) { match in
                        if let other = model.opportunity(for: match) {
                            MatchCard(model: model, match: match, opportunity: other, featured: false)
                        }
                    }
                }
            }
        } else {
            infoCard("No recommendations yet", symbol: "sparkles",
                     text: "Add skills, interests or a development goal to your profile, or check back when new opportunities are published.")
        }
    }

    private func infoCard(_ title: String, symbol: String, text: String) -> some View {
        UfuqCard {
            Label(title, systemImage: symbol).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Match card

private struct MatchCard: View {
    let model: RecommendationsViewModel
    let match: RecommendationMatch
    let opportunity: Opportunity
    let featured: Bool

    private var result: CVEvidenceResult? { model.evidence[match.opportunityID] }

    private var strength: (label: String, filled: Int) {
        switch model.totalScore(for: match) {
        case 18...: ("Strong match", 3)
        case 9...: ("Good match", 2)
        default: ("Possible match", 1)
        }
    }

    var body: some View {
        UfuqCard {
            HStack(alignment: .top) {
                strengthBadge
                Spacer()
                if let deadline = opportunity.applicationDeadline {
                    Label(deadline.formatted(date: .abbreviated, time: .omitted),
                          systemImage: "calendar")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(opportunity.title).font(featured ? .title3.bold() : .headline)
                Text("\(opportunity.organizationName) · \(opportunity.location)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            if !match.reasons.isEmpty {
                chipGroup(title: "Fits your profile") {
                    ForEach(match.reasons, id: \.self) { reason in
                        chip(shortReason(reason), symbol: "checkmark", tint: UfuqTheme.action)
                    }
                }
            }

            if let result, !result.verified.isEmpty {
                chipGroup(title: "In your CV") {
                    ForEach(result.verified, id: \.requirement) { item in
                        chip(RecommendationMatcher.displayInterest(item.requirement), symbol: "doc.text", tint: .green)
                    }
                }
            }

            if let result, !result.missing.isEmpty {
                chipGroup(title: "Not found in your CV") {
                    ForEach(Array(result.missing.prefix(4)), id: \.self) { skill in
                        chip(RecommendationMatcher.displayInterest(skill), symbol: nil, tint: .secondary, dashed: true)
                    }
                }
            }

            if let result, !result.verified.isEmpty {
                DisclosureGroup("See evidence from your CV") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(result.verified, id: \.requirement) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(RecommendationMatcher.displayInterest(item.requirement)).font(.caption.weight(.semibold))
                                Text("“\(item.cvLine)”")
                                    .font(.footnote).foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.footnote.weight(.medium))
                .tint(UfuqTheme.action)
            }
        }
    }

    // MARK: Pieces

    private var strengthBadge: some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(index < strength.filled ? UfuqTheme.action : UfuqTheme.border)
                        .frame(width: 14, height: 5)
                }
            }
            Text(strength.label).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(UfuqTheme.accent.opacity(0.18), in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private func chipGroup<Content: View>(title: String,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ChipFlowLayout(spacing: 6) { content() }
        }
    }

    private func chip(_ text: String, symbol: String?, tint: Color,
                      dashed: Bool = false) -> some View {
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

    /// "Matches your Technology skill" -> "Technology"; "Related to your interest in Mobile" -> "Mobile".
    private func shortReason(_ reason: String) -> String {
        var text = reason
        for prefix in ["Matches your ", "Related to your interest in ", "Related to your "] {
            if text.hasPrefix(prefix) { text = String(text.dropFirst(prefix.count)) }
        }
        if text.hasSuffix(" skill") { text = String(text.dropLast(" skill".count)) }
        return text
    }
}

// MARK: - Wrapping layout for chips

private struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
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
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
