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
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                SkillConstellationEmblem(skill: competency.skill, size: 46)
                Spacer(minLength: 0)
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
