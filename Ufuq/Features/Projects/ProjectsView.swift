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

    init(initialProjectID: String? = nil, presentation: WorkspacePresentation = .pushed, activeOnly: Bool = false,
         cohortID: String? = nil) {
        self.initialProjectID = initialProjectID
        self.presentation = presentation
        self.activeOnly = activeOnly
        self.cohortID = cohortID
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
                JourneyMilestonesView(project: project, presentation: presentation)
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
                JourneyMilestonesView(project: project, presentation: .pushed,
                                      cohortProjects: authentication.role == .coordinator ? projects.filter { $0.cohortID == project.cohortID } : [])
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
                JourneyMilestonesView(project: projectToOpen, presentation: .pushed)
            }
        }
        .task(id: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")/\(initialProjectID ?? "")") {
            await load()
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
