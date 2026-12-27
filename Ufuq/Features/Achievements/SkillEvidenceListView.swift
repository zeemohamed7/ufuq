import SwiftUI
import UfuqModels

/// Chronological evidence feed allowing students to inspect verified and pending items across skills.
struct SkillEvidenceListView: View {
    let snapshot: HorizonProgressSnapshot

    enum Filter: CaseIterable, Hashable {
        case all, verified, pending

        var title: String {
            switch self {
            case .all: "All"
            case .verified: "Verified"
            case .pending: "Pending"
            }
        }

        var symbol: String {
            switch self {
            case .all: "tray.full"
            case .verified: "checkmark.seal"
            case .pending: "clock"
            }
        }
    }

    @State private var filter: Filter = .all
    @State private var selectedCompetency: CompetencySummary?

    private var filteredEvidence: [SkillEvidenceItem] {
        switch filter {
        case .all:
            return snapshot.allEvidence
        case .verified:
            return snapshot.allEvidence.filter { $0.status == .verified }
        case .pending:
            return snapshot.allEvidence.filter { $0.status == .pending }
        }
    }

    var body: some View {
        WorkspacePage(title: "Evidence log") {
            UfuqFilterBar(
                label: "Filter skill evidence",
                selection: $filter,
                options: Filter.allCases,
                title: \.title,
                symbol: \.symbol
            )

            if filteredEvidence.isEmpty {
                UfuqGlassCard {
                    ContentUnavailableView(
                        emptyTitle,
                        systemImage: filter == .verified ? "checkmark.seal" : "doc.text.magnifyingglass",
                        description: Text(emptyMessage)
                    )
                }
            } else {
                ForEach(filteredEvidence) { item in
                    evidenceCard(item)
                }
            }
        }
        .skillDetailsModal(item: $selectedCompetency)
    }

    private func evidenceCard(_ item: SkillEvidenceItem) -> some View {
        Button {
            if let summary = snapshot.competencies.first(where: { $0.skill == item.skill }) {
                presentSkillDetails(summary, into: $selectedCompetency)
            }
        } label: {
            UfuqGlassCard {
                HStack(alignment: .top, spacing: 14) {
                    SkillConstellationEmblem(skill: item.skill, size: 42)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.skill.horizonTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                            Spacer(minLength: 4)
                            Text(item.status.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(item.status == .verified ? Color.green : UfuqTheme.gold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    (item.status == .verified ? Color.green : UfuqTheme.gold).opacity(0.15),
                                    in: Capsule()
                                )
                        }
                        Text(item.title)
                            .font(.headline)
                            .foregroundStyle(UfuqTheme.ink)
                        Text(item.detail)
                            .font(.subheadline)
                            .foregroundStyle(UfuqTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(item.source.label) · \(item.projectTitle) · \(item.recordedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens \(item.skill.horizonTitle) details")
    }

    private var emptyTitle: String {
        switch filter {
        case .all: "No Skill Evidence Yet"
        case .verified: "No Verified Evidence Yet"
        case .pending: "No Pending Evidence"
        }
    }

    private var emptyMessage: String {
        switch filter {
        case .all:
            "Approved CLP milestones, reflections, and supervisor meetings will populate your evidence log."
        case .verified:
            "Evidence appears here once milestones or meetings are approved and completed."
        case .pending:
            "Submitted milestones and scheduled meetings awaiting review or completion appear here."
        }
    }
}
