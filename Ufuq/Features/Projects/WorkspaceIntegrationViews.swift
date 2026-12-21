import SwiftUI
import UfuqModels

struct WorkspaceMilestonesPreview: View {
    let project: Project
    let milestones: [Milestone]
    let timeline: JourneyTimeline
    var showsProgress = false
    var isStudentStage = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    if showsProgress || milestones.count != 1 {
                        Text(project.title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    }
                    if showsProgress {
                        Text("\(timeline.approvedCount) of \(timeline.applicableCount) approved").font(.headline)
                        if let progress = timeline.progress {
                            ProgressView(value: progress).tint(UfuqTheme.action)
                        }
                        if let stage = timeline.current?.stage {
                            Text("Current stage · \(timeline.title(for: stage) ?? stage.workspaceTitle)")
                                .foregroundStyle(UfuqTheme.action)
                        }
                    }
                    if milestones.isEmpty {
                        ContentUnavailableView("No milestones assigned", systemImage: "calendar")
                    }
                    ForEach(milestones) { milestone in
                        let node = timeline.nodes.first { $0.milestone?.id == milestone.id }
                        MilestoneDetails(milestone: milestone, node: node, count: timeline.nodes.count,
                            showUpcoming: !isStudentStage || node?.id == timeline.nextUpcomingStageID,
                            awaitingPriorReview: isStudentStage && (node.map { timeline.awaitsPriorReview(for: $0) } ?? false))
                    }
                }
                .padding(UfuqTheme.spacing)
            }
            .background { WorkspaceBackground() }
            .navigationTitle(showsProgress ? "Journey progress" : milestones.count == 1 ? "Stage details" : "Milestones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
    }
}

struct MilestoneDetails: View {
    let milestone: Milestone
    let node: JourneyTimeline.Node?
    let count: Int
    var submitsInApp = false
    var showUpcoming = true
    var awaitingPriorReview = false
    var onOpenDetails: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    private var statusColor: Color {
        if milestone.isLaunchOverdue(dueDate: node?.dueDate) { return UfuqTheme.destructive }
        return switch milestone.status {
        case .approved: .green
        case .changesRequested: UfuqTheme.destructive
        case .pendingReview: .orange
        case .inProgress: UfuqTheme.gold
        case .upcoming, .notApplicable: UfuqTheme.action
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if milestone.status == .notApplicable, let reason = milestone.exemptionReason, !reason.isEmpty {
                Divider()
                sectionTitle("Exemption", icon: "info.circle", tint: UfuqTheme.gold)
                Text(reason).font(.subheadline)
            }
            Divider().padding(.vertical, 2)
            sectionTitle("What to do", icon: "text.alignleft", tint: UfuqTheme.action)
            Text(milestone.instructions.isEmpty ? "No instructions provided." : instructions)
                .font(.subheadline).lineSpacing(2).textSelection(.enabled)
            Divider().padding(.vertical, 2)
            sectionTitle("What to submit", icon: "doc.on.doc", tint: UfuqTheme.action)
            if milestone.requiredEvidence.isEmpty {
                Text("No evidence listed.").foregroundStyle(.secondary)
            }
            ForEach(Array(milestone.requiredEvidence.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1)").font(.caption.bold()).foregroundStyle(UfuqTheme.action)
                        .frame(width: 20, height: 20)
                        .background(UfuqTheme.action.opacity(0.12), in: Circle())
                    Text(item).font(.subheadline).textSelection(.enabled)
                }
            }
            if awaitingPriorReview, milestone.status == .upcoming {
                Label("Available after supervisor feedback on the previous stages.", systemImage: "lock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if !submitsInApp, !awaitingPriorReview, let url = milestone.moodleURL, url.scheme == "https" {
                Link(destination: url) { Label("Open Moodle", systemImage: "arrow.up.right.square") }
                    .buttonStyle(UfuqPrimaryButtonStyle())
            }
            if let onOpenDetails {
                Button("Open stage details", action: onOpenDetails)
                    .buttonStyle(UfuqPrimaryButtonStyle())
            }
        }
        .foregroundStyle(UfuqTheme.ink)
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: UfuqTheme.radius)
                .fill(LinearGradient(colors: [UfuqTheme.accent.opacity(scheme == .dark ? 0.23 : 0.10),
                                               UfuqTheme.surface], startPoint: .topTrailing, endPoint: .center))
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
                .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.action.opacity(0.3)) }
        }
    }

    private var instructions: String {
        guard submitsInApp else { return milestone.instructions }
        return milestone.instructions.replacingOccurrences(of: " in Moodle.", with: " in Ufuq.")
    }

    private var header: some View {
        HStack(spacing: UfuqTheme.compactSpacing) {
            VStack(alignment: .leading, spacing: 5) {
                if let node {
                    Text("Stage \(node.index + 1) of \(count) · \(node.stage.workspaceName)")
                        .font(.subheadline.bold()).foregroundStyle(UfuqTheme.action)
                }
                Text(node?.title ?? milestone.stage.workspaceTitle)
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if milestone.status != .upcoming || showUpcoming {
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 8, height: 8)
                        Text(milestone.stageStatusTitle(dueDate: node?.dueDate)).font(.subheadline.weight(.semibold))
                    }
                }
                if let due = milestone.dueAt ?? node?.dueDate {
                    Label("Due \(due.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                        .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let node, !typeSize.isAccessibilitySize {
                ZStack {
                    Ellipse().stroke(UfuqTheme.action.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        .frame(width: 74, height: 38).rotationEffect(.degrees(-30))
                    Image(node.planetAsset).resizable().scaledToFit().frame(width: 72, height: 72)
                        .shadow(color: UfuqTheme.accent.opacity(0.45), radius: 14)
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func sectionTitle(_ title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.footnote).foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(title).font(.subheadline.bold()).accessibilityAddTraits(.isHeader)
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


extension Milestone {
    func isLaunchOverdue(dueDate: Date? = nil) -> Bool {
        guard stage == .launch, status == .inProgress, let deadline = dueAt ?? dueDate else { return false }
        return deadline < .now
    }

    func stageStatusTitle(dueDate: Date? = nil) -> String {
        isLaunchOverdue(dueDate: dueDate) ? "Overdue" : status.workspaceTitle
    }
}
