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
                        Text(project.title).font(.subheadline.weight(.medium)).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    if showsProgress {
                        CheckpointApprovalProgress(approved: timeline.approvedCount, applicable: timeline.applicableCount)
                        if let stage = timeline.current?.stage {
                            Text("Current stage · \(timeline.title(for: stage) ?? stage.workspaceTitle)")
                                .foregroundStyle(UfuqTheme.action)
                        }
                    }
                    if milestones.isEmpty {
                        ContentUnavailableView("No milestones assigned", systemImage: "calendar")
                    }
                    ForEach(milestones) { milestone in
                        StageDetailsCard(milestone: milestone, timeline: timeline, isStudent: isStudentStage)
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
        .modifier(StageSheetSizing(enabled: !showsProgress && milestones.count == 1))
    }
}

struct StageDetailsCard: View {
    let milestone: Milestone
    let timeline: JourneyTimeline
    let isStudent: Bool

    var body: some View {
        let node = timeline.nodes.first { $0.milestone?.id == milestone.id }
        let locked = isStudent && (node.map { timeline.isSubmissionLocked(for: $0) } ?? false)
        MilestoneDetails(
            milestone: milestone, node: node, count: timeline.nodes.count,
            submitsInApp: isStudent && milestone.stage.supportsInAppSubmission,
            showUpcoming: !isStudent || (!locked && node?.id == timeline.nextUpcomingStageID),
            submissionLocked: locked,
            prerequisiteTitle: milestone.stage.submissionPrerequisite.flatMap { timeline.title(for: $0) },
            needsProposalApproval: !timeline.proposalAllows(milestone)
        )
    }
}

struct MilestoneDetails: View {
    let milestone: Milestone
    let node: JourneyTimeline.Node?
    let count: Int
    var submitsInApp = false
    var showUpcoming = true
    var submissionLocked = false
    var prerequisiteTitle: String?
    var needsProposalApproval = false
    var showsMoodleLink = true
    @Environment(\.dynamicTypeSize) private var typeSize
    private var statusColor: Color {
        if milestone.isLaunchOverdue(dueDate: node?.dueDate) { return UfuqTheme.destructive }
        return switch milestone.status {
        case .approved: UfuqTheme.success
        case .changesRequested: UfuqTheme.destructive
        case .pendingReview: UfuqTheme.gold
        case .inProgress: UfuqTheme.gold
        case .upcoming, .notApplicable: UfuqTheme.action
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if milestone.status == .notApplicable, let reason = milestone.exemptionReason, !reason.isEmpty {
                UfuqGlassCard {
                    sectionTitle("Exemption", icon: "info.circle", tint: UfuqTheme.gold)
                    Text(reason).font(.subheadline)
                }
            }
            StageMissionBriefing(text: milestone.instructions.isEmpty ? "No instructions provided." : instructions)
            StageRequirementsCard(requirements: node?.submissionRequirements, legacy: milestone.requiredEvidence)
            if submissionLocked, milestone.status == .upcoming || milestone.stage.supportsInAppSubmission {
                let message = milestone.stage.submissionPrerequisite.map { "Submit \(prerequisiteTitle ?? $0.workspaceTitle) first." }
                Label(needsProposalApproval ? "Your supervisor and industry partner must both approve the proposal first." : (message ?? "Available after supervisor feedback on the previous stages."), systemImage: "lock")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            } else if showsMoodleLink, !submitsInApp, !submissionLocked, let url = milestone.moodleURL, url.scheme == "https" {
                Link(destination: url) { Label("Open Moodle", systemImage: "arrow.up.right.square") }
                    .buttonStyle(UfuqPrimaryButtonStyle())
            }
        }
        .foregroundStyle(UfuqTheme.ink)
        .padding(16)
        .ufuqGlass(tint: UfuqTheme.accent.opacity(0.08))
    }

    private var instructions: String {
        guard submitsInApp else { return milestone.instructions }
        return milestone.instructions.replacingOccurrences(of: " in Moodle.", with: " in Ufuq.")
    }

    private var header: some View {
        HStack(spacing: UfuqTheme.compactSpacing) {
            VStack(alignment: .leading, spacing: 5) {
                if let node {
                    Text("MISSION \(node.index + 1) · \(node.stage.workspaceName.uppercased())")
                        .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                }
                Text(node?.title ?? milestone.stage.workspaceTitle)
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if milestone.status != .upcoming || showUpcoming {
                    CheckpointStatusLabel(title: milestone.stageStatusTitle(dueDate: node?.dueDate), tint: statusColor)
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
                    JourneyPlanetArtwork(asset: node.planetAsset, phase: Double(node.index)).frame(width: 72, height: 72)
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

struct StageSheetSizing: ViewModifier {
    var enabled = true
    @State private var height: CGFloat = 400

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                // Include the inline navigation bar above the scrollable content.
                ceil(geometry.contentSize.height + max(64, geometry.contentInsets.top))
            } action: { _, measured in
                if enabled, measured > 64 { height = measured }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents(enabled ? [.height(height)] : [.large])
    }
}


struct StageMissionBriefing: View {
    let text: String
    var body: some View {
        UfuqGlassCard {
            Label("Your mission", systemImage: "paperplane")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).lineSpacing(3)
                .foregroundStyle(UfuqTheme.secondaryText).textSelection(.enabled)
        }
    }
}

struct StageRequirementsCard: View {
    let requirements: [StageSubmissionRequirement]?
    let legacy: [String]

    var body: some View {
        UfuqGlassCard {
            Label("What to submit", systemImage: "square.stack.3d.up")
                .font(.headline).accessibilityAddTraits(.isHeader)
            if let requirements, !requirements.isEmpty {
                ForEach(Array(requirements.enumerated()), id: \.offset) { index, requirement in
                    if index > 0 { Divider() }
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: requirement.type == .pdf ? "doc.richtext" : "text.alignleft")
                            .foregroundStyle(UfuqTheme.action).frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(requirement.title).font(.subheadline.weight(.medium))
                            Text(requirement.optional ? "Optional" : "Required")
                                .font(.caption.weight(.medium)).foregroundStyle(UfuqTheme.action)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } else if !legacy.isEmpty {
                ForEach(Array(legacy.enumerated()), id: \.offset) { index, title in
                    if index > 0 { Divider() }
                    Label(title, systemImage: "doc.text").font(.subheadline)
                }
            } else {
                Text("No evidence listed.").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }
}
