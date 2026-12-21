import SwiftUI
import UfuqModels

struct AppTabs: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(WidgetNavigationRouter.self) private var widgetRouter

    @State private var selectedTab = 0
    @State private var postingExit = OpportunityExitGuard()
    @State private var studentLaunchState: StudentLaunchState?
    @State private var projectToOpenFromLaunch: String?
    @State private var submissionRouteToOpen: WidgetRoute?

    private struct StudentLaunchState {
        enum Outcome {
            case checking
            case onboarding(Project)
            case ready
            case failed(String)
        }

        let accountID: String
        let outcome: Outcome
    }

    var body: some View {
        Group {
            if authentication.role == .student {
                studentLaunchContent
            } else {
                tabs
            }
        }
        .task(id: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") {
            if authentication.role != .student {
                widgetRouter.clear()
                submissionRouteToOpen = nil
                return
            }
            await prepareStudentLaunch()
            applyPendingWidgetRoute()
        }
        .onChange(of: widgetRouter.pendingRoute) { _, _ in
            applyPendingWidgetRoute()
        }
        .onChange(of: authentication.role) { _, role in
            if role == .student {
                studentLaunchState = nil
            } else {
                widgetRouter.clear()
                submissionRouteToOpen = nil
            }
        }
    }

    @ViewBuilder private var studentLaunchContent: some View {
        if let accountID = authentication.account?.id,
           let state = studentLaunchState,
           state.accountID == accountID {
            switch state.outcome {
            case .checking:
                launchLoading
            case .onboarding(let project):
                PlacementOnboardingView(project: project) { startedProject in
                    projectToOpenFromLaunch = startedProject.id
                    selectedTab = 2
                    studentLaunchState = StudentLaunchState(accountID: accountID, outcome: .ready)
                    applyPendingWidgetRoute()
                }
            case .ready:
                tabs
            case .failed(let message):
                launchFailure(message)
            }
        } else {
            launchLoading
        }
    }

    private var launchLoading: some View {
        ZStack {
            JourneyAtmosphere()
            ProgressView("Checking your placement…")
                .foregroundStyle(UfuqTheme.ink)
        }
        .preferredColorScheme(.dark)
    }

    private func launchFailure(_ message: String) -> some View {
        VStack(spacing: UfuqTheme.spacing) {
            ContentUnavailableView("Unable to Check Your Placement", systemImage: "exclamationmark.triangle",
                                   description: Text(message))
            Button("Try again") { Task { await prepareStudentLaunch() } }
                .buttonStyle(UfuqPrimaryButtonStyle())
            Button("Continue to Home") {
                guard let accountID = authentication.account?.id else { return }
                studentLaunchState = StudentLaunchState(accountID: accountID, outcome: .ready)
                applyPendingWidgetRoute()
            }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { JourneyAtmosphere() }
        .preferredColorScheme(.dark)
    }

    @MainActor
    private func applyPendingWidgetRoute() {
        guard authentication.role == .student,
              let state = studentLaunchState,
              case .ready = state.outcome,
              let route = widgetRouter.consume() else {
            return
        }
        if let projectID = route.projectID {
            projectToOpenFromLaunch = projectID
        }
        submissionRouteToOpen = route.action == .addUpdate ? route : nil
        selectedTab = 2
    }

    private var tabs: some View {
        TabView(selection: Binding(get: { selectedTab }, set: { tab in
            guard tab != selectedTab else { return }
            postingExit.request { selectedTab = tab }
        })) {
            switch authentication.role {
            case .student:
                Tab("Home", systemImage: "house", value: 0) { destination("Home") { HomeView() } }
                Tab("Explore", systemImage: "safari", value: 1) { destination("Explore") { DiscoveryView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath", value: 2) {
                    destination("Journey") {
                        ProjectsView(
                            initialProjectID: projectToOpenFromLaunch,
                            initialSubmissionRoute: submissionRouteToOpen,
                            onConsumedSubmissionRoute: { submissionRouteToOpen = nil }
                        )
                    }
                }
            case .supervisor:
                Tab("Overview", systemImage: "house", value: 0) {
                    destination("Overview") {
                        SupervisorOverviewView(isDemo: false, onShowStudents: { selectedTab = 1 })
                    }
                }
                Tab("Students", systemImage: "person.2", value: 1) { destination("Students") { SupervisionView(isDemo: false) } }
                Tab("Reviews", systemImage: "checkmark.bubble", value: 2) { destination("Reviews") { ReviewsView(isDemo: false) } }
            case .industryPartner:
                Tab("Overview", systemImage: "house", value: 0) { destination("Overview") { StaffHomeView(role: .industryPartner) } }
                Tab("Postings", systemImage: "list.bullet.rectangle", value: 1) { destination("Postings") { PublishingView() } }
                Tab("Applicants", systemImage: "person.2", value: 2) { destination("Applicants") { ApplicationsView() } }
            case .coordinator:
                Tab("Overview", systemImage: "house", value: 0) { destination("Overview") { CoordinatorView() } }
                Tab("Cohort", systemImage: "person.3", value: 1) { destination("Cohort") { CohortsView() } }
                Tab("Structure", systemImage: "list.bullet.indent", value: 2) { destination("Structure") { StructureView() } }
            case nil:
                Tab("Welcome", systemImage: "house", value: 0) { SignInView() }
            }
            if authentication.role != nil {
                Tab("Profile", systemImage: "person.crop.circle", value: 3) { destination("Profile") { ProfileView() } }
            }
        }
        .environment(postingExit)
        .alert("Unsaved changes", isPresented: Binding(
            get: { postingExit.pending != nil }, set: { if !$0 { postingExit.pending = nil } })) {
            Button("Discard unsaved changes and leave", role: .destructive) { postingExit.leave() }
                .disabled(postingExit.saving)
            Button("Keep editing", role: .cancel) { postingExit.pending = nil }
        } message: {
            Text(postingExit.saving ? "Your draft is saving. Wait for it to finish before leaving." : "Your latest changes have not been saved. Stay to save or retry.")
        }
    }

    @MainActor private func prepareStudentLaunch() async {
        guard authentication.role == .student, let account = authentication.account else { return }
        studentLaunchState = StudentLaunchState(accountID: account.id, outcome: .checking)
        projectToOpenFromLaunch = nil
        do {
            let projects = try await FirebaseProjectService().projects(uid: account.id, role: .student)
            guard !Task.isCancelled, authentication.account?.id == account.id,
                  authentication.role == .student else { return }
            let acknowledged = try await FirebasePlacementOnboardingService()
                .acknowledgedProjectIDs(uid: account.id)
            guard !Task.isCancelled, authentication.account?.id == account.id,
                  authentication.role == .student else { return }
            if let pending = PlacementOnboarding.nextUnacknowledgedProject(
                from: projects,
                studentID: account.id,
                acknowledgedProjectIDs: acknowledged
            ) {
                studentLaunchState = StudentLaunchState(accountID: account.id, outcome: .onboarding(pending))
            } else {
                studentLaunchState = StudentLaunchState(accountID: account.id, outcome: .ready)
            }
        } catch {
            guard !Task.isCancelled, authentication.account?.id == account.id,
                  authentication.role == .student else { return }
            studentLaunchState = StudentLaunchState(accountID: account.id, outcome: .failed(error.localizedDescription))
        }
    }

    @ViewBuilder
    private func destination<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        WorkspaceNavigation(onHome: { postingExit.request { selectedTab = 0 } },
                            showNotifications: !(authentication.role == .student && title == "Home")) {
            if (authentication.role == .supervisor && (title == "Overview" || title == "Students" || title == "Reviews")) ||
                (authentication.role == .coordinator && (title == "Overview" || title == "Cohort" || title == "Structure")) {
                content()
            } else if title == "Home" || title == "Explore" || title == "Journey" ||
                        ((title == "Postings" || title == "Applicants") && authentication.role == .industryPartner) {
                content()
            } else if authentication.role == .coordinator &&
                        (title == "Overview" || title == "Cohort") {
                content()
            } else if title == "Profile" {
                if authentication.role == .supervisor {
                    SupervisorProfileView(onSelectTab: { selectedTab = $0 })
                } else {
                    ProfileView()
                }
            } else if title == "Overview" && authentication.role != .coordinator {
                ProjectsView()
            } else {
                FeaturePlaceholder(title: title, symbol: "rectangle.stack",
                    message: "This feature is not available yet.")
            }
        }
    }
}
