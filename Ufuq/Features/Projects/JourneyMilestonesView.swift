import SwiftUI
import UfuqModels

struct JourneyMilestonesView: View {
    let project: Project
    var inheritsWorkspaceToolbar = false
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.workspaceHomeAction) private var goHome
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var loading = true
    @State private var error: String?
    @State private var selectedMilestone: Milestone?
    @State private var expanded = false
    @State private var unavailable: String?
    @State private var partnerName: String?
    @State private var names: [String: String] = [:]

    private var key: String {
        "\(project.id)/\(project.journeyTemplateID)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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
                ProjectDiscussionCard(projectID: project.id)
                actions
                team
                journey
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.vertical, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background(UfuqTheme.background)
        .foregroundStyle(UfuqTheme.ink)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .toolbar {
            if !inheritsWorkspaceToolbar { WorkspaceToolbar(onHome: goHome) }
        }
        .task(id: key) { expanded = false; await load() }
        .task(id: key) {
            names = [:]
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
        .refreshable { await load() }
        .sheet(item: $selectedMilestone) { milestone in
            if authentication.role == .student && (milestone.stage == .launch || milestone.stage.isBiweeklyReflection) {
                LaunchMilestoneView(milestone: milestone, timeline: timeline, onSubmitted: { await load() })
            } else {
                WorkspaceMilestonesPreview(project: project, milestones: [milestone], timeline: timeline, isStudentStage: authentication.role == .student)
            }
        }
        .alert(unavailable ?? "", isPresented: Binding(get: { unavailable != nil }, set: { if !$0 { unavailable = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This feature isn’t connected yet.")
        }
    }

    private var actions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(spacing: 12) {
            layout {
                NavigationLink { ProjectBlockersView(projectID: project.id) } label: {
                    let canReport = authentication.role == .student && project.status == .active
                    tile(canReport ? "Report blocker" : "Blockers", canReport ? "Flag an issue" : "View reports", "flag", UfuqTheme.gold)
                }
                NavigationLink { MeetingsView() } label: {
                    tile("Next meeting", "None scheduled", "calendar", UfuqTheme.action)
                }
            }.fixedSize(horizontal: false, vertical: true)
            layout {
                Button { unavailable = "Brief & files" } label: {
                    tile("Brief & files", "No files yet", "doc", UfuqTheme.action)
                }
                Button { unavailable = "Updates & feedback" } label: {
                    tile("Updates & feedback", "No updates yet", "text.bubble", UfuqTheme.action)
                }
            }.fixedSize(horizontal: false, vertical: true)
        }.buttonStyle(.plain)
    }

    private func tile(_ title: String, _ subtitle: String, _ icon: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 6)
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .projectPanel()
    }

    private var team: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Team").font(.headline)
                Spacer()
                let s = project.studentIDs.count
                let t = project.supervisorIDs.count
                Text("\(s) \(s == 1 ? "student" : "students") · \(t) \(t == 1 ? "supervisor" : "supervisors")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let partnerName {
                member(nil, partnerName, "Industry partner")
                Divider()
            }
            if project.supervisorIDs.isEmpty { Text("Awaiting supervisor assignment").font(.subheadline) }
            ForEach(project.supervisorIDs, id: \.self) { id in
                member(id, project.supervisorDisplayName(for: id), "Supervisor")
                Divider()
            }
            ForEach(project.studentIDs, id: \.self) { id in
                member(id, names[id], "Student")
            }
        }.projectPanel()
    }

    private func member(_ id: String?, _ name: String?, _ role: String) -> some View {
        let own = id != nil && authentication.account?.id == id
        let value = (own ? authentication.account?.displayName : name) ?? role
        let label = value.isEmpty || value.contains("@") ? role : value
        return HStack(spacing: 12) {
            Text(String(label.split(separator: " ").prefix(2).compactMap(\.first)).uppercased())
                .font(.subheadline.bold()).foregroundStyle(UfuqTheme.action)
                .frame(width: 40, height: 40).background(UfuqTheme.accent.opacity(0.2), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(own ? "\(label) · You" : label).font(.subheadline.bold())
                Text(role).font(.caption).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder private var journey: some View {
        if loading {
            ProgressView("Loading Journey…").frame(maxWidth: .infinity)
        } else if let error {
            VStack { Text(error); Button("Try again") { Task { await load() } } }.projectPanel()
        } else if timeline.nodes.isEmpty {
            Text("No milestones assigned yet").projectPanel()
        } else {
            VStack(spacing: 12) {
                Button { expanded.toggle() } label: {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        journeyHeader(at: context.date)
                    }
                }.buttonStyle(.plain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
                if expanded {
                    if timeline.templateUnavailable {
                        Text("Showing assigned milestones only.").font(.caption)
                    }
                    JourneyStageTimeline(timeline: timeline) { selectedMilestone = $0 }
                }
            }.projectPanel()
        }
    }

    private func journeyHeader(at date: Date) -> some View {
        let overdue = (timeline.urgentCheckpoint(at: date)?.days ?? 0) < 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "list.bullet").foregroundStyle(UfuqTheme.action)
                    .frame(width: 36, height: 36)
                    .background(UfuqTheme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Journey").font(.headline)
                    Text("\(timeline.approvedCount) of \(timeline.applicableCount) approved").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption)
            }
            HStack(spacing: 3) {
                ForEach(timeline.nodes) { node in
                    let current = node.milestone != nil && node.milestone?.id == timeline.current?.id
                    Capsule().fill(node.milestone?.status == .approved ? UfuqTheme.action :
                        current ? (overdue ? UfuqTheme.destructive : UfuqTheme.gold) : UfuqTheme.border)
                        .frame(height: 6)
                }
            }.accessibilityHidden(true)
            if let current = timeline.current {
                HStack(spacing: 5) {
                    Circle().fill(overdue ? UfuqTheme.destructive : UfuqTheme.gold).frame(width: 8, height: 8)
                    Text("Now: \(timeline.title(for: current.stage) ?? current.stage.workspaceTitle)")
                    Text("· \(overdue ? "Overdue" : current.status.workspaceTitle)").bold()
                        .foregroundStyle(overdue ? UfuqTheme.destructive : UfuqTheme.action)
                }.font(.subheadline)
            } else {
                Text(timeline.hasUnassignedStages ? "Awaiting assignment" : timeline.progress == nil ? "No applicable stages" : "All applicable stages approved").font(.subheadline)
            }
        }.multilineTextAlignment(.leading).contentShape(Rectangle())
    }

    @MainActor private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        guard let account = authentication.account, let role = authentication.role,
              role == .student || role == .supervisor else { error = "Project unavailable."; return }
        do {
            let records = try await FirebaseProjectService().journey(project: project, uid: account.id, role: role)
            guard !Task.isCancelled, authentication.account?.id == account.id, authentication.role == role else { return }
            timeline = records
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

private extension View {
    func projectPanel() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(UfuqTheme.border) }
            .contentShape(RoundedRectangle(cornerRadius: 20))
    }
}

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
    var isBiweeklyReflection: Bool {
        [.orbit, .firstContact, .checkpoint, .alignment].contains(self)
    }
}
