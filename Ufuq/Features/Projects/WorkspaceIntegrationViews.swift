import SwiftUI
import UfuqModels

struct WorkspaceMilestonesPreview: View {
    let project: Project
    let milestones: [Milestone]
    var timeline: JourneyTimeline? = nil
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section(project.title) {
                    ForEach(milestones) { milestone in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(timeline?.title(for: milestone.stage) ?? milestone.stage.workspaceName).font(.headline)
                            Text(milestone.status.workspaceTitle).font(.subheadline)
                            Text(milestone.instructions).font(.subheadline)
                            if let due = milestone.dueAt { Text(due, style: .date).font(.footnote) }
                            ForEach(Array(milestone.requiredEvidence.enumerated()), id: \.offset) { _, requirement in
                                Text(requirement).font(.footnote)
                            }
                            if let url = milestone.moodleURL, url.scheme == "https" {
                                Link("Go to Moodle", destination: url)
                            }
                        }.padding(.vertical, 8)
                    }.listRowBackground(UfuqTheme.surface)
                }
            }.scrollContentBackground(.hidden).background(UfuqTheme.background)
                .navigationTitle("Milestones").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

extension JourneyStage {
    var workspaceName: String {
        switch self {
        case .launch: "Launch"
        case .orbit: "Orbit"
        case .firstContact: "First Contact"
        case .checkpoint: "Checkpoint"
        case .alignment: "Alignment"
        case .finalOrbit: "Final Orbit"
        case .landing: "Landing"
        default: "Custom stage"
        }
    }
    var workspaceTitle: String {
        switch self {
        case .launch: "Project Proposal"
        case .orbit: "Biweekly Reflection 1"
        case .firstContact: "Biweekly Reflection 2"
        case .checkpoint: "Biweekly Reflection 3"
        case .alignment: "Biweekly Reflection 4"
        case .finalOrbit: "Thesis & ES Reflection"
        case .landing: "Demo · Viva Voce"
        default: rawValue.hasPrefix("custom-") ? "Custom stage" : rawValue
        }
    }
}

extension MilestoneStatus {
    var workspaceTitle: String {
        switch self {
        case .approved: "Approved"
        case .changesRequested: "Changes requested"
        case .upcoming: "Upcoming"
        case .inProgress: "In progress"
        case .pendingReview: "Pending review"
        case .notApplicable: "Not applicable"
        }
    }
}
