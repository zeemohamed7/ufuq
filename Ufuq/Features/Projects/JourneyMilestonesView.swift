import SwiftUI
import UfuqModels

struct JourneyMilestonesView: View {
    let project: Project
    let presentation: WorkspacePresentation
    var cohortProjects: [Project] = []
    var initialStudentID: String? = nil
    var initialSubmissionRoute: WidgetRoute? = nil
    var onConsumedSubmissionRoute: () -> Void = {}
    @State private var selectedStudentID: String?
    @State private var cohort: Cohort?
    @State private var showingAssignment = false
    @State private var confirmation: SupervisorAssignmentConfirmation?
    @State private var cohortError = false
    private var isCoordinator: Bool { authentication.role == .coordinator }
    private var progressStudentID: String? {
        guard isCoordinator || authentication.role == .supervisor || authentication.role == .industryPartner else { return nil }
        if let id = selectedStudentID ?? initialStudentID, project.studentIDs.contains(id) { return id }
        return project.studentIDs.first
    }
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var loading = true
    @State private var error: String?
    @State private var selectedMilestone: Milestone?
    @State private var expanded = false
    @State private var meetingSummary = "Loading…"
    @State private var partnerName: String?
    @State private var names: [String: String] = [:]

    private var key: String {
        "\(project.id)/\(project.journeyTemplateID)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")"
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(project.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        HStack(spacing: 6) {
                            Circle().fill(project.status == .active ? Color.green : .secondary).frame(width: 8, height: 8)
                            Text(project.status.rawValue.capitalized).bold()
                                .foregroundStyle(project.status == .active ? Color.green : UfuqTheme.ink)
                            Text("· Started \(project.createdAt.formatted(.dateTime.day().month(.abbreviated).year()))")
                                .foregroundStyle(.secondary)
                        }.font(.subheadline)
                    }
                    if progressStudentID != nil && project.studentIDs.count > 1 { progressPicker }
                    if isCoordinator {
                        group("Progress") { journey }
                        currentStage
                        coordinatorActions
                    } else {
                        if authentication.role == .student && error == nil && timeline.isComplete {
                            NavigationLink {
                                CLPCompletionView(projectTitle: project.title, timeline: timeline)
                            } label: {
                                Label("View CLP completion", systemImage: "checkmark.seal")
                            }
                            .buttonStyle(WorkspaceActionStyle(primary: true))
                        } else {
                            currentStage
                        }
                        actions
                        projectSection
                    }
                    expandedTimeline
                    team
                }
                .padding(.horizontal, UfuqTheme.spacing)
                .padding(.vertical, 12)
                .padding(.bottom, geometry.safeAreaInsets.bottom)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .workspaceScreenTitle(presentation == .root ? "Journey" : "Project workspace", presentation: presentation)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(.visible, for: .tabBar)
        .task(id: key + "/" + (progressStudentID ?? "")) {
            expanded = false
            timeline = JourneyTimeline(milestones: [])
            await load()
        }
        .onChange(of: initialSubmissionRoute) { _, _ in
            consumeSubmissionRouteIfReady(using: timeline)
        }
        .sheet(isPresented: $showingAssignment) {
            if isCoordinator, let cohort {
                CoordinatorAssignSupervisorView(project: project, cohort: cohort, projects: cohortProjects) {
                    confirmation = $0
                }
            }
        }
        .overlay {
            if let confirmation {
                SupervisorAssignmentConfirmationOverlay(confirmation: confirmation) { self.confirmation = nil }
            }
        }
        .task(id: key) {
            names = [:]
            if isCoordinator {
                await loadCoordinatorContext()
                return
            }
            let service = FirebaseProjectMessagingService()
            for id in project.studentIDs where id != authentication.account?.id {
                let name = try? await service.studentDisplayName(projectID: project.id, studentID: id)
                guard !Task.isCancelled else { return }
                names[id] = name
            }
        }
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
        .task(id: key) { await loadMeeting() }
        .refreshable {
            await load()
            if isCoordinator { await loadCoordinatorContext() } else { await loadMeeting() }
        }
        .sheet(item: $selectedMilestone) { milestone in
            if authentication.role == .student && milestone.stage.supportsInAppSubmission {
                LaunchMilestoneView(milestone: milestone, timeline: timeline, onSubmitted: { await load() })
            } else {
                WorkspaceMilestonesPreview(project: project, milestones: [milestone], timeline: timeline, isStudentStage: authentication.role == .student)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).textCase(.uppercase).font(.footnote.bold()).foregroundStyle(.secondary)
            .padding(.leading, 4).accessibilityAddTraits(.isHeader)
    }

    private func group<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading(title)
            VStack(spacing: 0) { rows() }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .ufuqGlass(radius: 20)
        }
    }

    private var separator: some View {
        Divider().padding(.leading, ProjectProgressRow.textInset)
    }

    @ViewBuilder private var currentStage: some View {
        if error == nil, let current = timeline.current,
           let node = timeline.nodes.first(where: { $0.milestone?.id == current.id }) {
            let isStudent = authentication.role == .student
            let submitsInApp = isStudent && current.stage.supportsInAppSubmission
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                Button {
                    selectedMilestone = current
                } label: {
                    MilestoneDetails(
                        milestone: current,
                        node: node,
                        count: timeline.nodes.count,
                        submitsInApp: submitsInApp,
                        showUpcoming: !isStudent || node.id == timeline.nextUpcomingStageID,
                        submissionLocked: isStudent && timeline.isSubmissionLocked(for: node),
                        showsMoodleLink: false
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens stage details")
            }
        }
    }

    private var coordinatorActions: some View {
        group("Actions") {
            if cohortError {
                Button("Retry loading cohort and team") { Task { await loadCoordinatorContext() } }
                    .foregroundStyle(UfuqTheme.action).frame(minHeight: 52)
                separator
            }
            if let cohort {
                if cohort.isActive || !project.supervisorIDs.isEmpty {
                    Button { showingAssignment = true } label: {
                        ProjectProgressRow(
                            title: project.supervisorIDs.isEmpty ? "Assign supervisor" : "Manage supervisors",
                            subtitle: cohort.name, icon: "person.badge.shield.checkmark", tint: UfuqTheme.action
                        )
                    }
                    separator
                }
                NavigationLink {
                    CohortsView(initialSearchText: project.title, presentation: .pushed, initialCohort: cohort)
                } label: {
                    ProjectProgressRow(title: "Cohort progress", subtitle: cohort.name,
                                       icon: "chart.bar", tint: UfuqTheme.action)
                }
                separator
            } else if !cohortError {
                UfuqLoadingView("Loading cohort…").frame(minHeight: 52)
                separator
            }
            NavigationLink { ProjectBlockersView(projectID: project.id) } label: {
                ProjectProgressRow(title: "Escalated blockers", subtitle: "Review student reports",
                                   icon: "flag", tint: UfuqTheme.destructive)
            }
        }
    }

    private var progressPicker: some View {
        Menu {
            ForEach(Array(project.studentIDs.enumerated()), id: \.element) { index, id in
                Button(names[id] ?? "Student \(index + 1)") {
                    guard progressStudentID != id else { return }
                    selectedMilestone = nil
                    expanded = false
                    timeline = JourneyTimeline(milestones: [])
                    loading = true
                    selectedStudentID = id
                }
            }
        } label: {
            let index = project.studentIDs.firstIndex(of: progressStudentID ?? "") ?? 0
            Label(names[progressStudentID ?? ""] ?? "Student \(index + 1)", systemImage: "person")
                .font(.headline)
            Image(systemName: "chevron.up.chevron.down")
        }
        .tint(UfuqTheme.action)
        .accessibilityHint("Choose a student to view their progress")
    }

    private func loadCoordinatorContext() async {
        let service = FirebaseAcademicAccessService()
        cohortError = false
        cohort = nil
        names = [:]
        do {
            let result = try await service.cohort(cohortID: project.cohortID)
            guard !Task.isCancelled, isCoordinator else { return }
            cohort = result
            let entries = try await service.academicDirectory(cohortID: project.cohortID, role: .student)
            guard !Task.isCancelled, isCoordinator else { return }
            names = Dictionary(uniqueKeysWithValues: entries.filter { project.studentIDs.contains($0.id) }
                .map { ($0.id, $0.displayName) })
        } catch {
            guard !Task.isCancelled else { return }
            cohortError = true
        }
    }

    private var actions: some View {
        group("Actions") {
            ProjectDiscussionCard(projectID: project.id)
            separator
            NavigationLink { MeetingsView(projectID: project.id) } label: {
                ProjectProgressRow(title: "Next meeting", subtitle: meetingSummary, icon: "calendar", tint: .mint)
            }
            if authentication.role == .student || authentication.role == .supervisor {
                separator
                let canReport = authentication.role == .student && project.status == .active
                NavigationLink {
                    ProjectBlockersView(projectID: project.id, startReporting: canReport)
                } label: {
                    ProjectProgressRow(title: canReport ? "Report a blocker" : "Blockers",
                                       subtitle: canReport ? "Flag an issue to your supervisor" : "View reports",
                                       icon: "flag", tint: UfuqTheme.destructive)
                }
            }
        }
    }

    private var feedbackStudentID: String? {
        switch authentication.role {
        case .student: authentication.account?.id
        case .supervisor: progressStudentID
        default: nil
        }
    }

    private var projectSection: some View {
        group("Project") {
            NavigationLink {
                ProjectFilesView(projectID: project.id)
            } label: {
                ProjectProgressRow(title: "Shared files", subtitle: "Project PDFs", icon: "doc", tint: .indigo)
            }
            if let studentID = feedbackStudentID {
                separator
                NavigationLink {
                    ProjectFeedbackView(project: project, studentID: studentID,
                                        studentName: names[studentID], milestones: timeline.milestones)
                        .id(studentID)
                } label: {
                    ProjectProgressRow(title: "Updates & feedback",
                                       subtitle: names[studentID] ?? "Submissions and reviews",
                                       icon: "text.bubble", tint: .indigo)
                }
            }
            separator
            journey
        }
    }

    @ViewBuilder private var expandedTimeline: some View {
        if expanded, error == nil, !timeline.nodes.isEmpty {
            if timeline.templateUnavailable {
                Text("Showing assigned milestones only.").font(.caption)
            }
            GlassEffectContainer(spacing: 0) {
                JourneyStageTimeline(timeline: timeline) { selectedMilestone = $0 }
            }
        }
    }

    private var team: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                heading("Team")
                Spacer()
                let s = project.studentIDs.count
                let t = project.supervisorIDs.count
                Text("\(s) \(s == 1 ? "student" : "students") · \(t) \(t == 1 ? "supervisor" : "supervisors")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if authentication.role == .industryPartner, let uid = authentication.account?.id,
               project.industryPartnerIDs.contains(uid) {
                member(uid, partnerName, "Industry partner")
            } else if let partnerName {
                member(nil, partnerName, "Industry partner")
            }
            if project.supervisorIDs.isEmpty { Text("Awaiting supervisor assignment").font(.subheadline) }
            ForEach(project.supervisorIDs, id: \.self) { id in
                member(id, project.supervisorDisplayName(for: id), "Supervisor")
            }
            ForEach(project.studentIDs, id: \.self) { id in
                member(id, names[id], "Student")
            }
        }
    }

    private func member(_ id: String?, _ name: String?, _ role: String) -> some View {
        let own = id != nil && authentication.account?.id == id
        let value = (own ? authentication.account?.displayName : name) ?? role
        let label = value.isEmpty || value.contains("@") ? role : value
        let tint: Color = role == "Student" ? .mint : UfuqTheme.action
        return HStack(spacing: 12) {
            Text(String(label.split(separator: " ").prefix(2).compactMap(\.first)).uppercased())
                .font(.subheadline.bold()).foregroundStyle(tint)
                .frame(width: 40, height: 40).background(tint.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(own ? "\(label) · You" : label).font(.subheadline.bold())
                Text(role).font(.caption).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder private var journey: some View {
        if loading && timeline.nodes.isEmpty {
            UfuqLoadingView("Loading Journey…").frame(maxWidth: .infinity, minHeight: 68)
        } else if let error {
            VStack {
                Text(error).font(.subheadline)
                Button("Try again") { Task { await load() } }.frame(minHeight: 44)
            }.padding(.vertical, 12)
        } else if timeline.nodes.isEmpty {
            ProjectProgressRow(title: "Journey", subtitle: "No milestones assigned yet",
                               icon: "list.bullet", tint: UfuqTheme.action, chevron: nil)
        } else {
            Button { expanded.toggle() } label: {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    journeyHeader(at: context.date)
                }
            }.accessibilityValue(expanded ? "Expanded" : "Collapsed")
        }
    }

    private func journeyHeader(at date: Date) -> some View {
        let overdue = (timeline.urgentCheckpoint(at: date)?.days ?? 0) < 0
        let tint = overdue ? UfuqTheme.destructive : UfuqTheme.gold
        return VStack(alignment: .leading, spacing: 0) {
            ProjectProgressRow(title: "Journey", subtitle: "\(timeline.approvedCount) of \(timeline.applicableCount) approved",
                               icon: "list.bullet", tint: UfuqTheme.action, chevron: expanded ? "chevron.up" : "chevron.down")
            VStack(alignment: .leading, spacing: 8) {
                JourneyProgressSegments(timeline: timeline, tint: tint)
                if let current = timeline.current {
                    HStack(spacing: 5) {
                        Circle().fill(tint).frame(width: 8, height: 8)
                        Text(timeline.title(for: current.stage) ?? current.stage.workspaceTitle)
                        Text("· \(overdue ? "Overdue" : current.status.workspaceTitle)").bold()
                            .foregroundStyle(overdue ? UfuqTheme.destructive : UfuqTheme.action)
                    }
                } else {
                    Text(timeline.hasUnassignedStages ? "Awaiting assignment" : timeline.progress == nil ? "No applicable stages" : "All applicable stages approved")
                }
            }
            .font(.footnote)
            .padding(.leading, ProjectProgressRow.textInset)
            .padding(.bottom, 16)
        }.multilineTextAlignment(.leading).contentShape(Rectangle())
    }

    private func loadMeeting() async {
        guard !isCoordinator, let uid = authentication.account?.id, let role = authentication.role else { return }
        do {
            let inbox = try await FirebaseMeetingService().load(uid: uid, role: role, projectID: project.id, resolveNames: false)
            let team = try await FirebaseTeamMeetingService().load(projects: inbox.projects, uid: uid)
            guard !Task.isCancelled, uid == authentication.account?.id else { return }
            let now = Date()
            let requestStates = inbox.requests.map {
                ($0.startsAt, $0.listState(uid: uid, role: role, active: inbox.active($0), at: now))
            }
            let teamStates = team.map { ($0.startsAt, $0.listState(uid: uid, active: project.status == .active, at: now)) }
            let states = requestStates + teamStates
            let confirmedDates = states.filter { $0.1 == .confirmed }.map(\.0)
            if let next = confirmedDates.min() {
                meetingSummary = next.formatted(.dateTime.day().month().hour().minute())
            } else if states.contains(where: { $0.1 == .responseNeeded }) {
                meetingSummary = "Response needed"
            } else if states.contains(where: { $0.1 == .waiting }) {
                meetingSummary = "Waiting for responses"
            } else {
                meetingSummary = "None scheduled"
            }
        } catch {
            if !Task.isCancelled { meetingSummary = "View meetings" }
        }
    }

    @MainActor private func load() async {
        loading = true
        error = nil
        let studentID = progressStudentID
        defer { if studentID == progressStudentID && !Task.isCancelled { loading = false } }
        guard let account = authentication.account, let role = authentication.role else { error = "Project unavailable."; return }
        do {
            let records = try await FirebaseProjectService().journey(project: project, uid: account.id, role: role,
                                                                     studentID: studentID)
            guard !Task.isCancelled, studentID == progressStudentID, authentication.account?.id == account.id, authentication.role == role else { return }
            timeline = records
            if role == .student {
                if project.status == .active {
                    ProgressWidgetBridge.syncStudentProject(project, timeline: records)
                }
                consumeSubmissionRouteIfReady(using: records)
            }
        } catch {
            guard !Task.isCancelled, studentID == progressStudentID else { return }
            self.error = error.localizedDescription
        }
    }

    @MainActor private func consumeSubmissionRouteIfReady(using loadedTimeline: JourneyTimeline) {
        guard authentication.role == .student,
              let route = initialSubmissionRoute,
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

struct JourneyPlanetarySummary: View {
    let timeline: JourneyTimeline
    var onSelect: ((Milestone) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launched = false

    private var destination: CGFloat? {
        guard onSelect != nil, let current = timeline.current,
              let node = timeline.nodes.first(where: { $0.milestone?.id == current.id }) else { return nil }
        return timeline.nodes.count == 1 ? 0.5 : CGFloat(node.index) / CGFloat(timeline.nodes.count - 1)
    }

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
                    let artwork = ZStack {
                        if current { Image("JourneySummaryHalo").resizable() }
                        JourneyPlanetArtwork(asset: node.planetAsset, phase: Double(node.index))
                            .opacity(node.opacity(current: current))
                    }
                    .frame(width: size, height: size)
                    Group {
                        if let onSelect, let stage = node.milestone {
                            Button { onSelect(stage) } label: {
                                artwork
                                    .frame(width: min(44, spacing), height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(node.title ?? stage.stage.workspaceTitle)
                            .accessibilityValue(stage.status.workspaceTitle)
                            .accessibilityHint("Shows stage details")
                        } else {
                            artwork
                        }
                    }
                    .position(x: inset + span * t, y: count == 1 ? 50 : 30 + 184 * (t - 0.5) * (t - 0.5))
                }
                if let destination {
                    JourneyRocket(progress: launched || reduceMotion ? destination : 0,
                                  inset: inset, span: span, single: count == 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .onAppear {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.25)) {
                                launched = true
                            }
                        }
                }
            }
            .frame(width: width, height: 100, alignment: .topLeading)
        }
        .frame(height: destination == nil ? 100 : 130)
    }
}

/// Follow the same arc as the planets, leaving the stage buttons unobstructed.
nonisolated private struct JourneyRocket: View, Animatable {
    var progress: CGFloat
    let inset: CGFloat
    let span: CGFloat
    let single: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let offset = progress - 0.5
        let y = single ? 50 : 30 + 184 * offset * offset
        let slope = single ? 0 : 368 * offset / max(1, span)
        Image("LaunchReadyRocket").resizable().scaledToFit()
            .frame(width: 24, height: 36)
            .rotationEffect(.radians(.pi / 2 + atan(Double(slope))))
            .position(x: inset + span * progress, y: y + 38)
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
            JourneyPlanetArtwork(asset: node.planetAsset, phase: Double(node.index))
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
            if node.stage.supportsInAppSubmission && timeline.isSubmissionLocked(for: node) && node.milestone != nil {
                Label("Submission locked", systemImage: "lock")
                    .font(.caption).foregroundStyle(JourneyAppearance.muted)
            } else if node.milestone?.status != .upcoming || node.id == timeline.nextUpcomingStageID {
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
        .ufuqGlass(radius: 18, tint: current ? UfuqTheme.gold.opacity(0.08) : nil,
                   interactive: node.milestone != nil)
        .overlay {
            if current {
                RoundedRectangle(cornerRadius: 18).strokeBorder(UfuqTheme.gold.opacity(0.5))
                    .allowsHitTesting(false)
            }
        }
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

    func isSubmissionLocked(for node: Node) -> Bool {
        if let milestone = node.milestone, milestone.stage.supportsInAppSubmission {
            return [.upcoming, .inProgress, .changesRequested].contains(milestone.status) && !canSubmit(milestone)
        }
        return nodes.prefix { $0.id != node.id }.contains { preceding in
            // A decision or exemption clears the review gate.
            preceding.milestone?.status != .approved &&
            preceding.milestone?.status != .changesRequested &&
            preceding.milestone?.status != .notApplicable
        }
    }
}


extension JourneyStage {
    var supportsInAppSubmission: Bool { Self.defaults.contains(self) }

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

struct JourneyProgressSegments: View {
    let timeline: JourneyTimeline
    let tint: Color

    var body: some View {
        HStack(spacing: 3) {
            ForEach(timeline.nodes) { node in
                let current = node.milestone != nil && node.milestone?.id == timeline.current?.id
                Capsule().fill(node.milestone?.status == .approved ? UfuqTheme.action :
                    current ? tint : UfuqTheme.border).frame(height: 6)
            }
        }.accessibilityHidden(true)
    }
}
