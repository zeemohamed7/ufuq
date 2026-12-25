import SwiftUI
import UfuqModels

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
    @State private var visibleCount = 10
    @State private var coordinatorProjectID: String?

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
        .navigationDestination(item: $coordinatorProjectID) { id in
            if authentication.role == .coordinator, let project = projects.first(where: { $0.id == id }) {
                JourneyMilestonesView(project: project, presentation: .pushed,
                                      cohortProjects: projects.filter { $0.cohortID == project.cohortID })
            } else if loading {
                UfuqLoadingView()
            } else {
                ContentUnavailableView("Project unavailable", systemImage: "folder",
                                       description: Text(error ?? "Check your cohort access."))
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

    private var projectList: some View {
        WorkspacePage(title: activeOnly ? "Active projects" : "Projects") {
            if loading {
                UfuqLoadingView("Loading projects…").frame(maxWidth: .infinity)
            } else if let error {
                ContentUnavailableView("Unable to Load Projects", systemImage: "exclamationmark.triangle", description: Text(error))
                Button("Try again") { Task { await load() } }.buttonStyle(WorkspaceActionStyle())
            } else if projects.isEmpty {
                ContentUnavailableView(activeOnly ? "No Active Projects" : "No Projects Assigned",
                                       systemImage: "folder",
                                       description: Text(activeOnly ? "Active projects will appear here." : "Your projects will appear here once you are assigned to them."))
            } else if authentication.role == .coordinator {
                VStack(spacing: 0) {
                    ForEach(Array(projects.prefix(visibleCount))) { project in
                        if project.id != projects.first?.id { UfuqManagementDivider() }
                        Button { coordinatorProjectID = project.id } label: {
                            CoordinatorProjectRow(project: project)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, UfuqTheme.contentSpacing)
                .ufuqGlass()
                if projects.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: projects.count, pageSize: 10)
                }
            } else {
                ForEach(Array(projects.prefix(visibleCount))) { project in
                    if authentication.role == .student,
                       project.status == .active,
                       !acknowledgedProjectIDs.contains(project.id) {
                        Button { onboardingProject = project } label: {
                            projectCard(project, action: "Review placement welcome →")
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink {
                            if authentication.role == .student || authentication.role == .supervisor {
                                JourneyMilestonesView(project: project, presentation: .pushed)
                            } else {
                                StaffProjectWorkspaceView(project: project)
                            }
                        } label: {
                            projectCard(project, action: authentication.role == .student
                                       ? "Open CLP journey →" : "Open project workspace →")
                        }
                        .buttonStyle(.plain)
                    }
                }
                UfuqPaginationControl(visibleCount: $visibleCount, total: projects.count, pageSize: 10)
            }
        }
    }

    private func projectCard(_ project: Project, action: String) -> some View {
        UfuqCard {
            Text(project.title).font(.headline)
            Text(project.status.rawValue.capitalized).font(.subheadline).foregroundStyle(.secondary)
            Text(action).font(.subheadline).foregroundStyle(UfuqTheme.action)
        }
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
    @State private var unavailable: String?
    @State private var showingMilestones = false

    private var current: Milestone? { timeline.current }

    var body: some View {
        staffWorkspace
            .preferredColorScheme(.dark)
            .toolbar(.visible, for: .tabBar)
            .task(id: "\(project.id)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") { await loadMilestones() }
            .refreshable { await loadMilestones() }
            .sheet(isPresented: $showingMilestones) {
                WorkspaceMilestonesPreview(project: project, milestones: timeline.milestones, timeline: timeline)
            }
            .alert(unavailable ?? "Unavailable", isPresented: Binding(get: { unavailable != nil }, set: { if !$0 { unavailable = nil } })) {
                Button("OK", role: .cancel) { unavailable = nil }
            } message: {
                Text("This feature is not connected yet. No information has been saved or sent.")
            }
    }

    private var staffWorkspace: some View {
        WorkspacePage(title: "Project Workspace") {
            Text(project.title).font(.headline)
            UfuqCard {
                if loading {
                    UfuqLoadingView("Loading milestones…")
                } else if let error {
                    Text("Unable to load milestones").font(.subheadline.weight(.semibold))
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Try again") { Task { await loadMilestones() } }
                } else if timeline.nodes.isEmpty {
                    Text("No milestones assigned yet.").foregroundStyle(.secondary)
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
            WorkspaceSection(title: "Your Team") {
                UfuqCard {
                    Text("Team details are not available yet.").foregroundStyle(.secondary)
                }
            }.padding(.top, 16)
            WorkspaceSection(title: "Activity") {
                Text("Activity history is not available yet.").font(.subheadline).foregroundStyle(.secondary)
            }.padding(.top, 16)
            WorkspaceSection(title: "Quick Actions") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                    action("Microsoft Teams", icon: "person.3.fill", tint: UfuqTheme.action)
                    if authentication.role == .industryPartner {
                        NavigationLink { MeetingsView(projectID: project.id) } label: {
                            WorkspaceActionTile(title: "Meetings", icon: "calendar", tint: .mint)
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

    private func action(_ title: String, icon: String, tint: Color) -> some View {
        Button { unavailable = title } label: { WorkspaceActionTile(title: title, icon: icon, tint: tint) }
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
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border) }
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
    }
}
