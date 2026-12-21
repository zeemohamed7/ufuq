import SwiftUI
import UfuqModels

/// The student's assigned-project journey. All state comes from the existing server-only service.
struct JourneyMilestonesView: View {
    let project: Project
    var inheritsWorkspaceToolbar = false
    var initialSubmissionRoute: WidgetRoute? = nil
    var onConsumedSubmissionRoute: () -> Void = {}
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.workspaceHomeAction) private var goHome
    @State private var timeline = JourneyTimeline(milestones: [])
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
                    ProjectDetailsSection(project: project)
                } else if timeline.nodes.isEmpty {
                    ProjectDetailsSection(project: project)
                    ContentUnavailableView("No Milestones Assigned Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                           description: Text("Your milestones will appear here once they are assigned to this project."))
                } else {
                    JourneyMilestonesContent(project: project,
                                             studentName: authentication.account?.displayName ?? "",
                                             timeline: timeline) { selectedMilestone = $0 }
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
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .toolbar {
            if !inheritsWorkspaceToolbar { WorkspaceToolbar(onHome: goHome) }
        }
        .task(id: "\(project.id)/\(project.journeyTemplateID)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") { await load() }
        .onChange(of: initialSubmissionRoute) { _, _ in
            consumeSubmissionRouteIfReady(using: timeline)
        }
        .refreshable { await load() }
        .sheet(item: $selectedMilestone) { milestone in
            if milestone.stage.supportsInAppSubmission {
                LaunchMilestoneView(milestone: milestone, timeline: timeline, onSubmitted: { await load() })
            } else {
                WorkspaceMilestonesPreview(project: project, milestones: [milestone], timeline: timeline, isStudentStage: true)
            }
        }
    }

    @MainActor private func load() async {
        loading = true
        error = nil
        timeline = JourneyTimeline(milestones: [])
        defer { loading = false }
        guard let account = authentication.account, authentication.role == .student else {
            error = "Sign in as a student to view your journey."
            return
        }
        do {
            let records = try await FirebaseProjectService().journey(project: project, uid: account.id, role: .student)
            guard !Task.isCancelled, authentication.account?.id == account.id, authentication.role == .student else { return }
            timeline = records
            if project.status == .active {
                ProgressWidgetBridge.syncStudentProject(project, timeline: records)
            }
            consumeSubmissionRouteIfReady(using: records)
        } catch {
            guard !Task.isCancelled, authentication.account?.id == account.id else { return }
            self.error = error.localizedDescription
        }
    }

    @MainActor private func consumeSubmissionRouteIfReady(using loadedTimeline: JourneyTimeline) {
        guard let route = initialSubmissionRoute,
              route.action == .addUpdate,
              !loadedTimeline.milestones.isEmpty else {
            return
        }
        if let targetProjectID = route.projectID, targetProjectID != project.id {
            return
        }
        onConsumedSubmissionRoute()
        if let milestoneID = route.milestoneID,
           let target = loadedTimeline.milestones.first(where: { $0.id == milestoneID }) {
            selectedMilestone = target
        } else if let current = loadedTimeline.current {
            selectedMilestone = current
        }
    }
}

private struct ProjectDetailsSection: View {
    let project: Project
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var showingBlockerHelp = false
    @State private var partnerName: String?

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text("\(project.status.rawValue.capitalized) · Started \(project.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.subheadline).foregroundStyle(JourneyAppearance.muted)
                Divider()
                Label("Team", systemImage: "person.3")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                if let partnerName {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(partnerName).font(.subheadline.weight(.semibold))
                        Text("Industry partner").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                ProjectSupervisorsView(project: project)
                if let account = authentication.account,
                   project.studentIDs.contains(account.id), !account.displayName.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(account.displayName).font(.subheadline.weight(.medium))
                        Text("Student · You").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("\(project.studentIDs.count) \(project.studentIDs.count == 1 ? "student" : "students") · \(project.supervisorIDs.count) \(project.supervisorIDs.count == 1 ? "supervisor" : "supervisors")")
                    .font(.subheadline).foregroundStyle(.secondary)
                Divider()
                detail("Project brief & files", icon: "doc.text", message: "No files added yet")
                Divider()
                detail("Updates & feedback", icon: "bubble.left.and.bubble.right", message: "No updates yet")
                Divider()
                detail("Next meeting", icon: "calendar", message: "No meeting scheduled")
                Button { showingBlockerHelp = true } label: {
                    Label("Report blocker", systemImage: "flag")
                }
                .buttonStyle(WorkspaceActionStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 12)
        } label: {
            Label("Project details", systemImage: "info.circle")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }
        .tint(JourneyAppearance.accent)
        .padding(.horizontal, 16)
        .background(UfuqTheme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(JourneyAppearance.border) }
        .task(id: project.opportunityID) {
            partnerName = nil
            guard !project.industryPartnerIDs.isEmpty,
                  let opportunity = try? await FirebasePlacementOnboardingService()
                    .opportunity(for: project, includeClosed: true),
                  project.industryPartnerIDs.contains(opportunity.publisherID),
                  !Task.isCancelled else { return }
            let name = opportunity.organizationName.trimmingCharacters(in: .whitespacesAndNewlines)
            partnerName = name.isEmpty ? nil : name
        }
        .alert("Report blocker", isPresented: $showingBlockerHelp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Contact your supervisor directly. Reports cannot be sent from this screen yet.")
        }
    }

    private func detail(_ title: String, icon: String, message: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon).foregroundStyle(JourneyAppearance.accent)
        }
    }
}

/// Pure presentation also used for visual verification without bypassing authentication in the app.
struct JourneyMilestonesContent: View {
    let project: Project
    let studentName: String
    let timeline: JourneyTimeline
    let onSelect: (Milestone) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if timeline.templateUnavailable {
                Label("Template unavailable. Showing assigned milestones only.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
            }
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

            ProjectDetailsSection(project: project)

            VStack(alignment: .leading, spacing: 14) {
                Text("Semester Timeline · \(timeline.nodes.count) \(timeline.nodes.count == 1 ? "Stage" : "Stages")")
                    .font(JourneyAppearance.font(19, weight: .semibold, relativeTo: .title3))
                    .accessibilityAddTraits(.isHeader)
                JourneyStageTimeline(timeline: timeline, onSelect: onSelect)
            }
        }
    }

    @ViewBuilder private var summary: some View {
        if let current = timeline.current {
            Button { onSelect(current) } label: { JourneySummaryCard(projectTitle: project.title, studentName: studentName, timeline: timeline) }
                .buttonStyle(.plain)
                .accessibilityHint("View the current milestone and its Moodle link")
        } else {
            JourneySummaryCard(projectTitle: project.title, studentName: studentName, timeline: timeline)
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
                let stageDueDate = timeline.nodes.first { $0.milestone?.id == current.id }?.dueDate
                Text("\(timeline.title(for: current.stage) ?? current.stage.summaryTitle) · \(current.stageStatusTitle(dueDate: stageDueDate))")
                    .font(JourneyAppearance.font(14, weight: .semibold, relativeTo: .subheadline))
                let hasMoodle = current.moodleURL?.scheme == "https"
                let dueText = current.dueAt.map { "Due \($0.formatted(date: .abbreviated, time: .omitted))" }
                let subtitle = [dueText, hasMoodle ? "Submit on Moodle" : nil].compactMap { $0 }.joined(separator: " · ")
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(JourneyAppearance.font(12, relativeTo: .caption))
                        .foregroundStyle(JourneyAppearance.muted)
                }
                Text(actionTitle ?? "View \((timeline.title(for: current.stage) ?? current.stage.summaryTitle).lowercased()) →")
                    .font(JourneyAppearance.font(12, weight: .medium, relativeTo: .caption))
                    .foregroundStyle(JourneyAppearance.accent)
            } else {
                Text(timeline.hasUnassignedStages ? "Awaiting milestone assignment" : timeline.progress == nil ? "No applicable stages" : "All applicable milestones approved")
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

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let count = timeline.nodes.count
            let inset = width * 22 / 332
            let span = width - 2 * inset
            let spacing = span / CGFloat(max(1, count - 1))
            let diameter = min(40, spacing * 0.85)
            ZStack(alignment: .topLeading) {
                if count > 1 {
                    Image("JourneySummaryRoute").resizable().frame(width: width, height: 100)
                }
                ForEach(timeline.nodes) { node in
                    let t = count == 1 ? 0.5 : CGFloat(node.index) / CGFloat(max(1, count - 1))
                    let current = node.milestone != nil && node.milestone?.id == timeline.current?.id
                    let size = current ? diameter * 1.4 : diameter
                    ZStack {
                        if current { Image("JourneySummaryHalo").resizable() }
                        Image(node.planetAsset).resizable().scaledToFit()
                            .opacity(node.opacity(current: current))
                    }
                    .frame(width: size, height: size)
                    .position(x: inset + span * t, y: count == 1 ? 50 : 30 + 184 * (t - 0.5) * (t - 0.5))
                }
            }
            .frame(width: width, height: 100, alignment: .topLeading)
        }
        .frame(height: 100)
    }
}

private extension JourneyTimeline.Node {
    func opacity(current: Bool) -> Double {
        guard let milestone, milestone.status != .notApplicable else { return 0.3 }
        return milestone.status == .upcoming && !current ? 0.64 : 1
    }
}

private struct PlanetCenters: PreferenceKey {
    static var defaultValue: [Int: Anchor<CGPoint>] { [:] }
    static func reduce(value: inout [Int: Anchor<CGPoint>], nextValue: () -> [Int: Anchor<CGPoint>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct JourneyStageTimeline: View {
    let timeline: JourneyTimeline
    let onSelect: (Milestone) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var rowHeight = 148.0

    var body: some View {
        VStack(spacing: 8) {
            ForEach(timeline.nodes) { node in
                let current = node.milestone != nil && node.milestone?.id == timeline.current?.id
                if let milestone = node.milestone {
                    Button { onSelect(milestone) } label: { row(node, current: current) }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("View milestone instructions and evidence requirements")
                } else {
                    row(node, current: false).accessibilityElement(children: .combine)
                }
            }
        }
        .backgroundPreferenceValue(PlanetCenters.self) { anchors in
            GeometryReader { proxy in
                Path { path in
                    var previous: CGPoint?
                    for index in anchors.keys.sorted() {
                        guard let anchor = anchors[index] else { continue }
                        let point = proxy[anchor]
                        if let start = previous {
                            let mid = (start.y + point.y) / 2
                            path.addCurve(to: point, control1: CGPoint(x: start.x, y: mid),
                                          control2: CGPoint(x: point.x, y: mid))
                        } else { path.move(to: point) }
                        previous = point
                    }
                }
                .stroke(JourneyAppearance.accent.opacity(0.45),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 6]))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func row(_ node: JourneyTimeline.Node, current: Bool) -> some View {
        let leading = node.index.isMultiple(of: 2)
        return HStack(spacing: typeSize.isAccessibilitySize ? 8 : 16) {
            if leading { planet(node, current: current) }
            stageCard(node, current: current)
            if !leading { planet(node, current: current) }
        }
        .padding(leading ? .trailing : .leading, typeSize.isAccessibilitySize ? 0 : 16)
        .frame(minHeight: rowHeight + (current ? 20 : 0))
        .contentShape(Rectangle())
    }

    private func planet(_ node: JourneyTimeline.Node, current: Bool) -> some View {
        let status = node.milestone?.status
        return ZStack {
            if current { Image("JourneyHalo").resizable().frame(width: 96, height: 96) }
            Image(node.planetAsset).resizable().scaledToFit()
                .frame(width: current ? 116 : 100, height: current ? 116 : 100)
                .opacity(node.opacity(current: current))
            if status == .approved || status == .notApplicable {
                Image(systemName: status == .approved ? "checkmark" : "minus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .background(UfuqTheme.surface, in: Circle())
                    .overlay { Circle().strokeBorder(status == .approved ? UfuqTheme.gold : JourneyAppearance.muted) }
                    .offset(x: 27, y: 26)
            }
        }
        .frame(width: typeSize.isAccessibilitySize ? 64 : 100, height: 116)
        .scaleEffect(typeSize.isAccessibilitySize ? 0.64 : 1)
        .anchorPreference(key: PlanetCenters.self, value: .center) { [node.index: $0] }
        .accessibilityHidden(true)
    }

    private func stageCard(_ node: JourneyTimeline.Node, current: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(node.index + 1). \(node.title ?? node.stage.workspaceTitle)")
                .font(JourneyAppearance.font(16, weight: .semibold, relativeTo: .callout))
            Text(node.stage.workspaceName)
                .font(JourneyAppearance.font(12, relativeTo: .caption))
                .foregroundStyle(JourneyAppearance.muted)
            if node.milestone?.status != .upcoming || node.id == timeline.nextUpcomingStageID {
                Text(node.milestone?.stageStatusTitle(dueDate: node.dueDate) ?? "Awaiting assignment")
                    .font(JourneyAppearance.font(12, relativeTo: .caption))
                    .foregroundStyle(node.milestone?.isLaunchOverdue(dueDate: node.dueDate) == true
                                     ? UfuqTheme.destructive : JourneyAppearance.muted)
            }
            if let due = node.dueDate {
                Text("Due \(due.formatted(date: .abbreviated, time: .omitted))")
                    .font(JourneyAppearance.font(12, relativeTo: .caption))
                    .foregroundStyle(JourneyAppearance.muted)
            }
            if let milestone = node.milestone, milestone.status == .notApplicable, let reason = milestone.exemptionReason, !reason.isEmpty {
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


extension JourneyTimeline {
    var nextUpcomingStageID: String? {
        nodes.first { $0.milestone?.status == .upcoming }?.id
    }

    func awaitsPriorReview(for node: Node) -> Bool {
        nodes.prefix { $0.id != node.id }.contains { preceding in
            // A decision or exemption clears the review gate.
            preceding.milestone?.status != .approved &&
            preceding.milestone?.status != .changesRequested &&
            preceding.milestone?.status != .notApplicable
        }
    }
}


extension JourneyStage {
    var supportsInAppSubmission: Bool { Self.defaults.contains(self) }

    var submissionPrerequisite: JourneyStage? {
        switch self {
        case .finalOrbit: .alignment
        case .landing: .finalOrbit
        default: isBiweeklyReflection ? .launch : nil
        }
    }

    var submissionAction: String {
        switch self {
        case .launch: "Submit proposal"
        case .finalOrbit: "Submit thesis and reflection"
        case .landing: "Submit demo materials"
        default: "Submit reflection"
        }
    }

    var isBiweeklyReflection: Bool {
        [.orbit, .firstContact, .checkpoint, .alignment].contains(self)
    }
}
