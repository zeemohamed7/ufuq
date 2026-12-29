import SwiftUI
import UfuqModels

extension View {
    /// Presents the centered Figma Skill Details modal over a full-screen dimmed backdrop.
    func skillDetailsModal(item: Binding<CompetencySummary?>) -> some View {
        fullScreenCover(item: item) { competency in
            SkillDetailsModalView(competency: competency)
                .presentationBackground(.clear)
        }
    }

    func presentSkillDetails(_ competency: CompetencySummary, into selection: Binding<CompetencySummary?>) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            selection.wrappedValue = competency
        }
    }
}

/// Centered modal card matching the Figma Skill Details Modal with expandable evidence records.
struct SkillDetailsModalView: View {
    let competency: CompetencySummary

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.scenePhase) private var scenePhase
    @State private var revealStep = 20
    @State private var badgeRevealed = false

    @State private var appeared = false
    @State private var expandedEvidenceID: String?
    @State private var evidenceContentHeight: CGFloat = 44

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .opacity(appeared ? 1 : 0)
                .onTapGesture { close() }
                .accessibilityHidden(true)

            ViewThatFits(in: .vertical) {
                cardContent.fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    cardContent
                }
                .scrollBounceBehavior(.basedOnSize)
            }
                .opacity(appeared ? 1 : 0)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.97)
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                appeared = true
            }
        }
        .task(id: "\(authentication.account?.id ?? "")/\(competency.skill.rawValue)") {
            await revealEarnedSkill()
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { revealStep = 20; badgeRevealed = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { revealStep = 20; badgeRevealed = true }
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                SkillConstellationEmblem(skill: competency.skill, size: competency.verifiedCount > 0 ? 64 : 46,
                                         revealStep: revealStep)
                Spacer(minLength: 0)
                if competency.verifiedCount > 0 {
                    Label("Skill earned", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(UfuqTheme.action.opacity(0.12), in: Capsule())
                        .opacity(badgeRevealed ? 1 : 0)
                        .scaleEffect(reduceMotion || badgeRevealed ? 1 : 0.96)
                }
                if competency.isGrowthArea {
                    Text("Growth area")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(UfuqTheme.action.opacity(0.14), in: Capsule())
                }
            }

            Text(competency.skill.horizonTitle)
                .font(.title2.bold())
                .foregroundStyle(UfuqTheme.ink)
                .accessibilityAddTraits(.isHeader)

            evidenceSection

            Text("Next goal: \(formattedGoalSentence)")
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Button("Done") { close() }
                .buttonStyle(WorkspaceActionStyle(primary: true, pill: true))
                .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: 380, alignment: .leading)
        .ufuqGlass(radius: 28)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
    }

    @MainActor private func revealEarnedSkill() async {
        guard competency.verifiedCount > 0, let accountID = authentication.account?.id else { return }
        let key = "horizon.skillReveal.\(accountID).\(competency.skill.rawValue)"
        guard !UserDefaults.standard.bool(forKey: key), !reduceMotion, scenePhase == .active else {
            revealStep = 20; badgeRevealed = true
            UserDefaults.standard.set(true, forKey: key)
            return
        }
        revealStep = 0
        badgeRevealed = false
        for step in 1...20 {
            do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
            guard authentication.account?.id == accountID else { return }
            if reduceMotion || scenePhase != .active { revealStep = 20; break }
            revealStep = step
        }
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.75)) {
            badgeRevealed = true
        }
        UserDefaults.standard.set(true, forKey: key)
        AccessibilityNotification.Announcement("\(competency.skill.horizonTitle) skill earned.").post()
    }

    @ViewBuilder
    private var evidenceSection: some View {
        if competency.evidence.isEmpty {
            Text("No evidence recorded for this skill yet.")
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let maxListHeight: CGFloat = dynamicTypeSize.isAccessibilitySize ? 280 : 210
            ScrollView {
                evidenceRows
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.size.height
                    } action: { height in
                        evidenceContentHeight = height
                    }
            }
            .frame(height: min(evidenceContentHeight, maxListHeight))
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var evidenceRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(competency.evidence) { item in
                let isExpanded = expandedEvidenceID == item.id
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        expandedEvidenceID = isExpanded ? nil : item.id
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.summaryLine)
                                .font(.subheadline)
                                .foregroundStyle(UfuqTheme.secondaryText)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UfuqTheme.secondaryText)
                                .accessibilityHidden(true)
                        }
                        if isExpanded {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(item.source.label) · \(item.projectTitle) · \(item.recordedAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UfuqTheme.action)
                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(UfuqTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isExpanded ? "Collapse evidence details" : "Show evidence details")
            }
        }
    }

    private var formattedGoalSentence: String {
        guard let first = competency.nextGoal.first else { return competency.nextGoal }
        return first.lowercased() + competency.nextGoal.dropFirst()
    }

    private func close() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { dismiss() }
    }
}
