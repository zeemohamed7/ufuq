import SwiftUI
import UfuqModels

/// Read-only integration surface until the milestone owner's complete journey flow lands.
struct WorkspaceMilestonesPreview: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Campus Companion").font(.headline)
                    Text("\(ProjectWorkspaceSample.approvedCount) of 7 milestones approved")
                        .monospacedDigit()
                    if let fraction = JourneyProgress.fraction(for: ProjectWorkspaceSample.milestones) {
                        ProgressView(value: fraction)
                    }
                    Text("Read-only demo overview. Milestone submission and review tools are not connected yet.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.listRowBackground(UfuqTheme.surface)
                Section("Milestones & deliverables") {
                    ForEach(ProjectWorkspaceSample.milestones) { milestone in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(milestone.stage.workspaceTitle).font(.headline)
                            Text(milestone.stage.workspaceName + " · " + milestone.status.workspaceTitle)
                                .font(.subheadline).foregroundStyle(.secondary)
                            if milestone.stage == .checkpoint {
                                Text("Due 22 Oct · Reflection 3 of 4")
                                Text("Dr House’s feedback: Add a test result and clarify your contribution.")
                                    .font(.subheadline)
                                Text("Required: reflection, project-work evidence, test evidence and an individual contribution statement.")
                                    .font(.footnote).foregroundStyle(.secondary)
                                Link("Go to Moodle", destination: WorkspaceStyle.moodle)
                                    .frame(minHeight: 44)
                            }
                        }.padding(.vertical, 8)
                    }.listRowBackground(UfuqTheme.surface)
                }
            }
            .scrollContentBackground(.hidden).background(UfuqTheme.background)
            .navigationTitle("Milestones & feedback").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

enum WorkspaceResource: String, CaseIterable, Identifiable {
    case brief = "Project brief.pdf"
    case evidence = "Evidence guide"
    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .brief: "Scope, deliverables and team roles"
        case .evidence: "What to include in your checkpoint"
        }
    }
}

struct WorkspaceResourceView: View {
    let resource: WorkspaceResource
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(resource.rawValue, systemImage: "doc.text")
            } description: {
                Text("\(resource.subtitle). This prototype names the resource, but no downloadable file has been attached yet.")
            } actions: {
                Link("Open Moodle", destination: WorkspaceStyle.moodle)
            }
            .background(UfuqTheme.background)
            .navigationTitle("Project resource").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private extension JourneyStage {
    var workspaceName: String {
        switch self {
        case .launch: "Launch"
        case .orbit: "Orbit"
        case .firstContact: "First Contact"
        case .checkpoint: "Checkpoint"
        case .alignment: "Alignment"
        case .finalOrbit: "Final Orbit"
        case .landing: "Landing"
        }
    }
    var workspaceTitle: String {
        switch self {
        case .launch: "Project proposal"
        case .orbit: "Biweekly reflection 1"
        case .firstContact: "Biweekly reflection 2"
        case .checkpoint: "Biweekly reflection 3"
        case .alignment: "Biweekly reflection 4"
        case .finalOrbit: "Thesis & ES reflection"
        case .landing: "Demo · Viva voce"
        }
    }
}

private extension MilestoneStatus {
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
