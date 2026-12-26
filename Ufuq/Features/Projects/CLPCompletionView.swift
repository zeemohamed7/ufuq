import SwiftUI
import UfuqModels

struct CLPCompletionView: View {
    let projectTitle: String
    let timeline: JourneyTimeline

    var body: some View {
        WorkspacePage(title: "CLP Completion") {
            Label("CLP Journey complete", systemImage: "checkmark.seal.fill")
                .font(.largeTitle.bold())
                .foregroundStyle(UfuqTheme.action)
                .accessibilityAddTraits(.isHeader)
            Text(projectTitle)
                .font(.title3.weight(.semibold))
            Text("All \(timeline.approvedCount) required milestones approved.")
                .foregroundStyle(UfuqTheme.secondaryText)

            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text("Milestones")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(timeline.nodes) { node in
                    if let milestone = node.milestone {
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            Label(node.title ?? node.stage.workspaceTitle,
                                  systemImage: milestone.status == .approved ? "checkmark.circle" : "minus.circle")
                                .font(.subheadline.weight(.semibold))
                            Text(milestone.status.workspaceTitle)
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
