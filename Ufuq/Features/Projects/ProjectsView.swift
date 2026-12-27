import SwiftUI
import UfuqModels

struct ProjectWorkspacesLink: View {
    static let title = "Project workspaces"

    var body: some View {
        NavigationLink { ProjectsView() } label: {
            UfuqManagementRow(title: Self.title, symbol: "folder", color: UfuqTheme.action)
        }
    }
}

struct ProjectsView: View {
    let initialProjectID: String?
    let presentation: WorkspacePresentation
    let activeOnly: Bool
    let cohortID: String?
    let initialSubmissionRoute: WidgetRoute?
    let onConsumedSubmissionRoute: () -> Void

    init(
        initialProjectID: String? = nil,
        presentation: WorkspacePresentation = .pushed,
        activeOnly: Bool = false,
        cohortID: String? = nil,
        initialSubmissionRoute: WidgetRoute? = nil,
        onConsumedSubmissionRoute: @escaping () -> Void = {}
    ) {
        self.initialProjectID = initialProjectID
        self.presentation = presentation
        self.activeOnly = activeOnly
        self.cohortID = cohortID
        self.initialSubmissionRoute = initialSubmissionRoute
        self.onConsumedSubmissionRoute = onConsumedSubmissionRoute
    }

    @Environment(AuthenticatedSession.self) private var authentication
    @State private var projects: [Project] = []
    @State private var loading = true
    @State private var error: String?
    @State private var acknowledgedProjectIDs: Set<String> = []
    @State private var onboardingProject: Project?
    @State private var projectToOpen: Project?
    @State private var openProjectLink = false
    @State private var routeAfterOnboarding: Project?
    @State private var selectedProjectID: String?

    private var studentProject: Project? {
        let active = projects.filter { $0.status == .active }
        guard authentication.role == .student, !loading, error == nil else { return nil }
        if active.count == 1, let project = active.first, acknowledgedProjectIDs.contains(project.id) {
            return project
        }
        return active.isEmpty && projects.count == 1 ? projects.first : nil
    }

    var body: some View {
        Group {
            if let project = studentProject {
                JourneyMilestonesView(
                    project: project,
                    presentation: presentation,
                    initialSubmissionRoute: initialSubmissionRoute,
                    onConsumedSubmissionRoute: onConsumedSubmissionRoute
                )
            } else {
                if presentation == .root {
                    projectList.workspaceScreenTitle("Journey", presentation: .root)
                } else {
                    projectList
                }
            }
        }
        .navigationDestination(item: $selectedProjectID) { id in
            if let project = projects.first(where: { $0.id == id }) {
                if authentication.role == .industryPartner {
                    StaffProjectWorkspaceView(project: project)
                } else {
                    JourneyMilestonesView(project: project, presentation: .pushed,
                                          cohortProjects: authentication.role == .coordinator ? projects.filter { $0.cohortID == project.cohortID } : [])
                }
            } else if loading {
                UfuqLoadingView()
            } else {
                ContentUnavailableView("Project unavailable", systemImage: "folder",
                                       description: Text(error ?? "Check your project access."))
            }
        }
        .onChange(of: CoordinatorRefreshCenter.shared.revision) { _, _ in
            if authentication.role == .coordinator { Task { await load(keepSelection: true) } }
        }
        .navigationDestination(isPresented: $openProjectLink) {
            if let projectToOpen {
                JourneyMilestonesView(
                    project: projectToOpen,
                    presentation: .pushed,
                    initialSubmissionRoute: initialSubmissionRoute,
                    onConsumedSubmissionRoute: onConsumedSubmissionRoute
                )
            }
        }
        .task(id: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")/\(initialProjectID ?? "")") {
            await load()
        }
        .onChange(of: initialSubmissionRoute) { _, route in
            guard let route,
                  authentication.role == .student,
                  !loading,
                  studentProject == nil else { return }
            let targetID = route.projectID ?? initialProjectID
            if let targetID,
               let project = projects.first(where: { $0.id == targetID && $0.status == .active }),
               !showsJourneyAsRoot(for: project) {
                projectToOpen = project
                openProjectLink = true
            }
        }
        .refreshable { await load() }
        .fullScreenCover(item: $onboardingProject, onDismiss: {
            guard let routeAfterOnboarding else { return }
            self.routeAfterOnboarding = nil
            if !showsJourneyAsRoot(for: routeAfterOnboarding) {
                projectToOpen = routeAfterOnboarding
                openProjectLink = true
            }
        }) { project in
            PlacementOnboardingView(project: project) { completedProject in
                acknowledgedProjectIDs.insert(completedProject.id)
                routeAfterOnboarding = completedProject
                onboardingProject = nil
            }
        }
    }

    private var projectListTitle: String {
        if activeOnly { return "Active projects" }
        switch authentication.role {
        case .supervisor, .industryPartner: return ProjectWorkspacesLink.title
        default: return "Projects"
        }
    }

    private var projectList: some View {
        WorkspacePage(title: projectListTitle) {
            if loading {
                UfuqLoadingView("Loading projects…").frame(maxWidth: .infinity)
            } else if let error {
                ContentUnavailableView("Unable to Load Projects", systemImage: "exclamationmark.triangle", description: Text(error))
                Button("Try again") { Task { await load() } }.buttonStyle(WorkspaceActionStyle())
            } else if projects.isEmpty {
                ContentUnavailableView(activeOnly ? "No Active Projects" : "No Projects Assigned",
                                       systemImage: "folder",
                                       description: Text(activeOnly ? "Active projects will appear here." : "Your projects will appear here once you are assigned to them."))
            } else if let role = authentication.role {
                ProjectList(projects: projects, role: role, activeOnly: activeOnly, needsWelcome: needsWelcome) { project in
                    if needsWelcome(project) {
                        onboardingProject = project
                    } else {
                        selectedProjectID = project.id
                    }
                }
            }
        }
    }

    private func needsWelcome(_ project: Project) -> Bool {
        authentication.role == .student && project.status == .active && !acknowledgedProjectIDs.contains(project.id)
    }

    private func showsJourneyAsRoot(for project: Project) -> Bool {
        let active = projects.filter { $0.status == .active }
        return active.count == 1 && active.first?.id == project.id &&
            acknowledgedProjectIDs.contains(project.id)
    }

    @MainActor private func load(keepSelection: Bool = false) async {
        if !keepSelection { projects = [] }
        error = nil
        loading = true
        defer { loading = false }
        guard let account = authentication.account, let role = authentication.role else {
            error = "Sign in to view your projects."; return
        }
        do {
            let service = FirebaseProjectService()
            let result: [Project]
            if role == .coordinator, let cohortID {
                result = try await service.projects(cohortID: cohortID)
            } else {
                result = try await service.projects(uid: account.id, role: role)
            }
            guard authentication.account?.id == account.id, authentication.role == role else { return }
            projects = activeOnly ? result.filter { $0.status == .active } : result
            if role == .student {
                acknowledgedProjectIDs = try await FirebasePlacementOnboardingService()
                    .acknowledgedProjectIDs(uid: account.id)
                guard authentication.account?.id == account.id, authentication.role == role else { return }
                if !result.contains(where: { $0.status == .active }) {
                    ProgressWidgetBridge.syncNoActiveProject()
                    if initialSubmissionRoute != nil {
                        onConsumedSubmissionRoute()
                    }
                }
            }
            if let initialProjectID,
               let project = result.first(where: { $0.id == initialProjectID && $0.status == .active }),
               role == .student,
               !showsJourneyAsRoot(for: project) {
                projectToOpen = project
                openProjectLink = true
            }
        } catch {
            guard authentication.account?.id == account.id, authentication.role == role else { return }
            projects = []
            self.error = error.localizedDescription
        }
    }
}

private struct StaffProjectWorkspaceView: View {
    let project: Project
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var loading = true
    @State private var error: String?
    @State private var showingMilestones = false
    @State private var showingTeamsUnavailable = false
    @State private var members: [DiscussionMember] = []
    @State private var teamLoading = true
    @State private var teamError: String?

    private var current: Milestone? { timeline.current }

    var body: some View {
        staffWorkspace
            .toolbar(.visible, for: .tabBar)
            .task(id: "\(project.id)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") { await loadWorkspace() }
            .refreshable { await loadWorkspace() }
            .sheet(isPresented: $showingMilestones) {
                WorkspaceMilestonesPreview(project: project, milestones: timeline.milestones, timeline: timeline)
            }
            .alert("Microsoft Teams", isPresented: $showingTeamsUnavailable) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("This feature is not connected yet. No information has been saved or sent.")
            }
    }

    private var staffWorkspace: some View {
        WorkspacePage(title: "Project Workspace") {
            Text(project.title).font(.headline)
            if authentication.role == .industryPartner {
                UfuqGlassCard {
                    Label("Shared project workspace", systemImage: "person.3.sequence.fill")
                        .font(.headline).foregroundStyle(UfuqTheme.action)
                    Text(project.status.rawValue.capitalized).font(.subheadline)
                    Text("Discuss the project, arrange meetings and share files with your team.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            } else {
                UfuqGlassCard {
                    if loading {
                        UfuqLoadingView("Loading milestones…")
                    } else if let error {
                        Text("Unable to load milestones").font(.subheadline.weight(.semibold))
                        Text(error).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        Button("Try again") { Task { await loadWorkspace() } }
                    } else if timeline.nodes.isEmpty {
                        Text("No milestones assigned yet.").foregroundStyle(UfuqTheme.secondaryText)
                    } else {
                        if let current {
                            Text("CURRENT · \((timeline.title(for: current.stage) ?? current.stage.workspaceName).uppercased())")
                                .font(.caption.weight(.semibold)).foregroundStyle(JourneyAppearance.muted)
                            if let due = current.dueAt {
                                Text("Due \(due.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.headline)
                                TimelineView(.periodic(from: .now, by: 60)) { context in
                                    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: context.date),
                                                                               to: Calendar.current.startOfDay(for: due)).day ?? 0
                                    Text(days == 0 ? "Due today" : days > 0 ? "\(days) days remaining" : "\(-days) days overdue")
                                        .font(.subheadline).foregroundStyle(JourneyAppearance.muted)
                                }
                            }
                            Text(current.status.workspaceTitle).font(.subheadline)
                            if !current.instructions.isEmpty { Text(current.instructions).font(.subheadline) }
                            if let url = current.moodleURL, url.scheme == "https" {
                                Link("Go to Moodle", destination: url).buttonStyle(WorkspaceActionStyle(primary: true))
                            }
                        }
                        if authentication.role != .student {
                            Button("View milestones and evidence requirements") { showingMilestones = true }
                                .buttonStyle(WorkspaceActionStyle())
                        }
                        if current == nil {
                            Text(timeline.hasUnassignedStages ? "Awaiting milestone assignment" : timeline.progress == nil ? "No applicable stages" : "All applicable milestones approved")
                        }
                    }
                }
            }
            WorkspaceSection(title: "Your Team") {
                UfuqGlassCard {
                    if teamLoading {
                        UfuqLoadingView("Loading team…")
                    } else if let teamError {
                        Text("Unable to load team").font(.headline)
                        Text(teamError).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        Button("Try again") { Task { await loadWorkspace() } }
                    } else if members.isEmpty {
                        Text("No team members assigned.").foregroundStyle(UfuqTheme.secondaryText)
                    } else {
                        ForEach(members) { member in
                            if member.id != members.first?.id { Divider() }
                            HStack(spacing: UfuqTheme.contentSpacing) {
                                Image(systemName: member.role == "Student" ? "person" : "person.badge.shield.checkmark")
                                    .font(.title2).foregroundStyle(UfuqTheme.action)
                                    .frame(width: 40, height: 40)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(member.name == member.role ? "Name unavailable" : member.name)
                                        .font(.subheadline.weight(.semibold))
                                    Text(member.role).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            WorkspaceSection(title: "Quick Actions") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                    Button { showingTeamsUnavailable = true } label: {
                        WorkspaceActionTile(title: "Microsoft Teams", icon: "person.3.fill", tint: UfuqTheme.action)
                    }
                    if authentication.role == .industryPartner {
                        NavigationLink { PartnerProjectApprovalsView(project: project) } label: {
                            WorkspaceActionTile(title: "Partner approvals", icon: "checkmark.seal", tint: UfuqTheme.action)
                        }
                        NavigationLink { MeetingsView(projectID: project.id) } label: {
                            WorkspaceActionTile(title: "Meetings", icon: "calendar", tint: UfuqTheme.success)
                        }
                        NavigationLink { ProjectDiscussionView(projectID: project.id) } label: {
                            WorkspaceActionTile(title: "Project discussion", icon: "bubble.left", tint: UfuqTheme.action)
                        }
                        NavigationLink { ProjectFilesView(projectID: project.id) } label: {
                            WorkspaceActionTile(title: "Shared files", icon: "doc", tint: .indigo)
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
    }

    @MainActor private func loadWorkspace() async {
        teamLoading = true
        teamError = nil
        members = []
        do {
            let latest = try await FirebaseProjectMessagingService().project(id: project.id)
            let roster = await DiscussionMember.roster(latest, ids: latest.studentIDs + latest.supervisorIDs)
            try Task.checkCancellation()
            members = roster
        } catch {
            if !Task.isCancelled { teamError = error.localizedDescription }
        }
        teamLoading = false
        if authentication.role != .industryPartner { await loadMilestones() }
    }

    @MainActor private func loadMilestones() async {
        guard authentication.role != .student else { return }
        timeline = JourneyTimeline(milestones: []); error = nil; loading = true
        defer { loading = false }
        guard let account = authentication.account, let role = authentication.role else {
            error = "Sign in to view milestones."; return
        }
        do {
            let records = try await FirebaseProjectService().journey(project: project, uid: account.id, role: role)
            guard !Task.isCancelled, authentication.account?.id == account.id, authentication.role == role else { return }
            timeline = records
        } catch {
            guard !Task.isCancelled, authentication.account?.id == account.id, authentication.role == role else { return }
            self.error = error.localizedDescription
        }
    }
}

private struct WorkspaceActionTile: View {
    let title: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: icon).font(.title2).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 144, alignment: .topLeading)
        .foregroundStyle(UfuqTheme.ink)
        .ufuqGlass(interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
    }
}
