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
            let headerLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            headerLayout {
                SkillConstellationEmblem(skill: competency.skill, size: competency.verifiedCount > 0 ? 64 : 46,
                                         revealStep: revealStep)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 8) {
                    if competency.verifiedCount > 0 {
                        Label("Skill earned", systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                            .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(UfuqTheme.action.opacity(0.12), in: Capsule())
                            .opacity(badgeRevealed ? 1 : 0)
                            .scaleEffect(reduceMotion || badgeRevealed ? 1 : 0.96)
                    }
                    if competency.isGrowthArea {
                        Text("Growth area")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UfuqTheme.secondaryText)
                            .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
                    }
                }
            }

            Text(competency.skill.horizonTitle)
                .font(.title2.bold())
                .foregroundStyle(UfuqTheme.ink)
                .accessibilityAddTraits(.isHeader)

            evidenceSection

            VStack(alignment: .leading, spacing: 8) {
                Label("Next goal", systemImage: "scope")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                Text(competency.nextGoal)
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(UfuqTheme.action.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))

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
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Evidence").font(.headline).foregroundStyle(UfuqTheme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Text("\(competency.evidence.count) \(competency.evidence.count == 1 ? "record" : "records")")
                        .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                }
                evidenceRows
            }
        }
    }

    private var evidenceRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(competency.evidence) { item in
                let isExpanded = expandedEvidenceID == item.id
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            expandedEvidenceID = isExpanded ? nil : item.id
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: item.status == .verified ? "checkmark.circle.fill" : "clock")
                                .foregroundStyle(item.status == .verified ? UfuqTheme.success : UfuqTheme.gold)
                                .font(.subheadline).frame(width: 22, height: 22)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(evidenceTitle(item)).font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UfuqTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 8) {
                                        Text(item.status.label)
                                        Text(item.recordedAt, format: .dateTime.day().month(.abbreviated).year())
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.status.label)
                                        Text(item.recordedAt, format: .dateTime.day().month(.abbreviated).year())
                                    }
                                }
                                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold)).padding(.top, 4)
                                .foregroundStyle(UfuqTheme.secondaryText)
                                .accessibilityHidden(true)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(isExpanded ? "Collapse evidence details" : "Show evidence details")
                    .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                    if isExpanded {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.source.label).font(.caption.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                            Text(item.projectTitle).font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                            if !item.detail.isEmpty {
                                Text(item.detail).font(.footnote).foregroundStyle(UfuqTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            }
                        }
                        .padding(.leading, 32).padding(.bottom, 16)
                    }
                    if item.id != competency.evidence.last?.id { Divider().padding(.leading, 32) }
                }
            }
        }
    }

    private func evidenceTitle(_ item: SkillEvidenceItem) -> String {
        if let stage = item.stageLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !stage.isEmpty {
            return stage
        }
        let suffix = " verification"
        return item.title.hasSuffix(suffix) ? String(item.title.dropLast(suffix.count)) : item.title
    }

    private func close() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { dismiss() }
    }
}
