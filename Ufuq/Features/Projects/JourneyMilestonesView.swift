import SwiftUI
import UfuqModels

/// The student's assigned-project journey. All state comes from the existing server-only service.
struct JourneyMilestonesView: View {
    let project: Project
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.workspaceHomeAction) private var goHome
    @State private var milestones: [Milestone] = []
    @State private var loading = true
    @State private var error: String?
    @State private var selectedMilestone: Milestone?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("CLP Journey")
                    .font(JourneyAppearance.font(22, weight: .semibold, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                if loading {
                    ProgressView("Loading milestones…")
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else if let error {
                    ContentUnavailableView("Unable to Load Milestones", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                } else if milestones.isEmpty {
                    ContentUnavailableView("No Milestones Assigned Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                           description: Text("Your milestones will appear here once they are assigned to this project."))
                } else {
                    JourneyMilestonesContent(projectTitle: project.title,
                                             studentName: authentication.account?.displayName ?? "",
                                             milestones: milestones) { selectedMilestone = $0 }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background { JourneyAtmosphere() }
        .foregroundStyle(UfuqTheme.ink)
        .preferredColorScheme(.dark)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .toolbar { WorkspaceToolbar(onHome: goHome) }
        .task(id: "\(project.id)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") { await load() }
        .refreshable { await load() }
        .sheet(item: $selectedMilestone) { milestone in
            // Reuse the existing read-only milestone/evidence screen; no submission flow is invented.
            WorkspaceMilestonesPreview(project: project, milestones: [milestone])
                .preferredColorScheme(.dark)
        }
    }

    @MainActor private func load() async {
        loading = true
        error = nil
        milestones = []
        defer { loading = false }
        guard let account = authentication.account, authentication.role == .student else {
            error = "Sign in as a student to view your journey."
            return
        }
        do {
            let records = try await FirebaseProjectService().milestones(projectID: project.id, uid: account.id, role: .student)
            guard !Task.isCancelled, authentication.account?.id == account.id, authentication.role == .student else { return }
            milestones = records
        } catch {
            guard !Task.isCancelled, authentication.account?.id == account.id else { return }
            self.error = error.localizedDescription
        }
    }
}

/// Pure presentation also used for visual verification without bypassing authentication in the app.
struct JourneyMilestonesContent: View {
    let projectTitle: String
    let studentName: String
    let milestones: [Milestone]
    let onSelect: (Milestone) -> Void

    private var timeline: JourneyTimeline { JourneyTimeline(milestones: milestones) }
    private var reflectionCount: Int {
        milestones.filter {
            [.orbit, .firstContact, .checkpoint, .alignment].contains($0.stage) && $0.status != .notApplicable
        }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            summary
            NavigationLink { MeetingsView() } label: {
                Text("Meet with supervisor")
                    .font(JourneyAppearance.font(14, weight: .semibold, relativeTo: .subheadline))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(UfuqTheme.surface.opacity(0.92)).interactive(), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(JourneyAppearance.border) }

            VStack(alignment: .leading, spacing: 14) {
                Text("Semester Timeline · \(reflectionCount) \(reflectionCount == 1 ? "Reflection" : "Reflections")")
                    .font(JourneyAppearance.font(19, weight: .semibold, relativeTo: .title3))
                    .accessibilityAddTraits(.isHeader)
                JourneyStageTimeline(timeline: timeline, onSelect: onSelect)
            }
        }
    }

    @ViewBuilder private var summary: some View {
        if let current = timeline.current {
            Button { onSelect(current) } label: { JourneySummaryCard(projectTitle: projectTitle, studentName: studentName, timeline: timeline) }
                .buttonStyle(.plain)
                .accessibilityHint("View the current milestone and its Moodle link")
        } else {
            JourneySummaryCard(projectTitle: projectTitle, studentName: studentName, timeline: timeline)
        }
    }
}

struct JourneySummaryCard: View {
    let projectTitle: String
    let studentName: String
    let timeline: JourneyTimeline
    var actionTitle: String? = nil

    private var progressText: String {
        guard timeline.progress != nil else { return "No applicable stages" }
        return "\(timeline.approvedCount) of \(timeline.applicableCount) milestones approved"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(projectTitle)
                .font(JourneyAppearance.font(18, weight: .semibold, relativeTo: .headline))
            // Supervisor names are not available to this account's service. Use the authenticated name.
            Text(studentName.isEmpty ? progressText : "\(studentName) · \(progressText)")
                .font(JourneyAppearance.font(12, relativeTo: .caption))
                .foregroundStyle(JourneyAppearance.muted)
            JourneyPlanetarySummary(timeline: timeline)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Journey progress")
                .accessibilityValue(progressText)
            if let current = timeline.current {
                Text("\(current.stage.summaryTitle) · \(current.status.workspaceTitle)")
                    .font(JourneyAppearance.font(14, weight: .semibold, relativeTo: .subheadline))
                let hasMoodle = current.moodleURL?.scheme == "https"
                let dueText = current.dueAt.map { "Due \($0.formatted(date: .abbreviated, time: .omitted))" }
                let subtitle = [dueText, hasMoodle ? "Submit on Moodle" : nil].compactMap { $0 }.joined(separator: " · ")
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(JourneyAppearance.font(12, relativeTo: .caption))
                        .foregroundStyle(JourneyAppearance.muted)
                }
                Text(actionTitle ?? "View \(current.stage.summaryTitle.lowercased()) →")
                    .font(JourneyAppearance.font(12, weight: .medium, relativeTo: .caption))
                    .foregroundStyle(JourneyAppearance.accent)
            } else {
                Text(timeline.progress == nil ? "No applicable stages" : "All applicable milestones approved")
                    .font(JourneyAppearance.font(14, weight: .semibold, relativeTo: .subheadline))
                if let actionTitle {
                    Text(actionTitle).font(JourneyAppearance.font(12, relativeTo: .caption))
                        .foregroundStyle(JourneyAppearance.accent)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UfuqTheme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(JourneyAppearance.border) }
    }
}

/// Shared planetary progress artwork for Journey and the student dashboard.
struct JourneyPlanetarySummary: View {
    let timeline: JourneyTimeline
    private let centers: [CGPoint] = [
        CGPoint(x: 22, y: 76), CGPoint(x: 70, y: 49), CGPoint(x: 118, y: 35),
        CGPoint(x: 166, y: 30), CGPoint(x: 214, y: 35), CGPoint(x: 262, y: 49), CGPoint(x: 310, y: 76)
    ]

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Image("JourneySummaryRoute").resizable().frame(width: geometry.size.width, height: 100)
                ForEach(Array(JourneyStage.allCases.enumerated()), id: \.element) { index, stage in
                    let milestone = timeline.milestones.first { $0.stage == stage }
                    let isCurrent = milestone != nil && milestone?.id == timeline.current?.id
                    ZStack {
                        if isCurrent { Image("JourneySummaryHalo").resizable().frame(width: 56, height: 56) }
                        Image(stage.planetAsset).resizable().scaledToFit()
                            .frame(width: isCurrent ? 56 : 40, height: isCurrent ? 56 : 40)
                            .opacity(milestone == nil || milestone?.status == .notApplicable ? 0.3 :
                                     milestone?.status == .upcoming && !isCurrent ? 0.62 : 1)
                    }
                    .position(x: centers[index].x / 332 * geometry.size.width, y: centers[index].y)
                }
            }
        }
        .frame(height: 100)
    }
}

private struct JourneyStageTimeline: View {
    let timeline: JourneyTimeline
    let onSelect: (Milestone) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var rowHeight = 148.0

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(timeline.milestones.enumerated()), id: \.element.id) { index, milestone in
                let isCurrent = milestone.id == timeline.current?.id
                Button { onSelect(milestone) } label: {
                    HStack(spacing: typeSize.isAccessibilitySize ? 8 : 16) {
                        if index.isMultiple(of: 2) { planet(milestone, current: isCurrent) }
                        stageCard(milestone, current: isCurrent)
                        if !index.isMultiple(of: 2) { planet(milestone, current: isCurrent) }
                    }
                    .padding(index.isMultiple(of: 2) ? .trailing : .leading, typeSize.isAccessibilitySize ? 0 : 16)
                    .frame(minHeight: rowHeight + (isCurrent ? 20 : 0))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("View milestone instructions and evidence requirements")
            }
        }
        .background {
            // The supplied route is decorative; real statuses and stage cards remain independent.
            if timeline.milestones.count == 7 && !typeSize.isAccessibilitySize {
                Image("JourneyRoute").resizable().accessibilityHidden(true)
            }
        }
    }

    private func planet(_ milestone: Milestone, current: Bool) -> some View {
        ZStack {
            if current { Image("JourneyHalo").resizable().frame(width: 96, height: 96) }
            Image(milestone.stage.planetAsset).resizable().scaledToFit()
                .frame(width: current ? 116 : 100, height: current ? 116 : 100)
                .opacity(milestone.status == .notApplicable ? 0.3 : milestone.status == .upcoming && !current ? 0.64 : 1)
            if milestone.status == .approved || milestone.status == .notApplicable {
                Image(systemName: milestone.status == .approved ? "checkmark" : "minus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .background(UfuqTheme.surface, in: Circle())
                    .overlay { Circle().strokeBorder(milestone.status == .approved ? UfuqTheme.gold : JourneyAppearance.muted) }
                    .offset(x: 27, y: 26)
            }
        }
        .frame(width: typeSize.isAccessibilitySize ? 64 : 100, height: 116)
        .scaleEffect(typeSize.isAccessibilitySize ? 0.64 : 1)
        .accessibilityHidden(true)
    }

    private func stageCard(_ milestone: Milestone, current: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(milestone.stage.sequence). \(milestone.stage.workspaceTitle)")
                .font(JourneyAppearance.font(16, weight: .semibold, relativeTo: .callout))
            Text(milestone.stage.workspaceName)
                .font(JourneyAppearance.font(12, relativeTo: .caption))
                .foregroundStyle(JourneyAppearance.muted)
            Text(milestone.status.workspaceTitle)
                .font(JourneyAppearance.font(12, relativeTo: .caption))
                .foregroundStyle(JourneyAppearance.muted)
            if let due = milestone.dueAt {
                Text("Due \(due.formatted(date: .abbreviated, time: .omitted))")
                    .font(JourneyAppearance.font(12, relativeTo: .caption))
                    .foregroundStyle(JourneyAppearance.muted)
            }
            if milestone.status == .notApplicable, let reason = milestone.exemptionReason, !reason.isEmpty {
                Text(reason).font(JourneyAppearance.font(12, relativeTo: .caption)).foregroundStyle(JourneyAppearance.muted)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UfuqTheme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(current ? UfuqTheme.gold.opacity(0.22) : JourneyAppearance.border) }
    }
}

struct JourneyAtmosphere: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                UfuqTheme.background
                Image("JourneyViolet").resizable().frame(width: 600, height: 600).blur(radius: 85)
                    .position(x: geometry.size.width * 345 / 412, y: 225)
                Image("JourneyHorizon").resizable().frame(width: 420, height: 390).blur(radius: 80)
                    .position(x: 40, y: 695)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension JourneyStage {
    var sequence: Int { (JourneyStage.allCases.firstIndex(of: self) ?? 0) + 1 }
    var planetAsset: String { "Journey" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var summaryTitle: String {
        switch self {
        case .orbit: "Reflection 1"
        case .firstContact: "Reflection 2"
        case .checkpoint: "Reflection 3"
        case .alignment: "Reflection 4"
        default: workspaceTitle
        }
    }
}
