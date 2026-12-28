import SwiftUI
import UfuqModels

/// Displays all eight employability skills with their custom constellations and live evidence status.
struct SkillConstellationsView: View {
    let snapshot: HorizonProgressSnapshot

    @State private var selectedCompetency: CompetencySummary?

    var body: some View {
        WorkspacePage(title: "Employability skills") {
            Text("Eight skills developed through your CLP evidence.")
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)

            VStack(alignment: .leading, spacing: 18) {
                ForEach(snapshot.competencies) { summary in
                    Button {
                        presentSkillDetails(summary, into: $selectedCompetency)
                    } label: {
                        HStack(spacing: 16) {
                            SkillConstellationEmblem(skill: summary.skill, size: 48)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(summary.skill.horizonTitle)
                                    .font(.headline)
                                    .foregroundStyle(UfuqTheme.ink)
                                Text(summary.constellationStatusText)
                                    .font(.subheadline)
                                    .foregroundStyle(UfuqTheme.secondaryText)
                            }
                            Spacer(minLength: 8)
                            if summary.isGrowthArea {
                                Text("Goal")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UfuqTheme.action)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(UfuqTheme.action.opacity(0.14), in: Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .padding(16)
                        .ufuqGlass(radius: 20, interactive: true)
                        .contentShape(RoundedRectangle(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(summary.skill.horizonTitle), \(summary.constellationStatusText)")
                    .accessibilityHint("Opens skill details and evidence")
                }
            }
            .padding(.top, 4)
        }
        .skillDetailsModal(item: $selectedCompetency)
    }
}
