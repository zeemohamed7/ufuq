import SwiftUI
import UfuqModels

enum AppTab: Hashable {
    case home, explore, journey, students, reviews, postings, applicants, cohort, structure, chat, profile
}

@MainActor
@Observable
final class AppTabController {
    var selectedTab: AppTab = .home
    let postingExit = OpportunityExitGuard()

    func open(_ tab: AppTab) {
        guard tab != selectedTab else { return }
        postingExit.request { self.selectedTab = tab }
    }
}

struct AppTabs: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(WidgetNavigationRouter.self) private var widgetRouter
    @Environment(SystemNotificationService.self) private var systemNotifications
    @Environment(\.scenePhase) private var scenePhase

    @State private var tabController = AppTabController()
    private var selectedTab: AppTab {
        get { tabController.selectedTab }
        nonmutating set { tabController.selectedTab = newValue }
    }
    private var postingExit: OpportunityExitGuard { tabController.postingExit }
    @State private var studentLaunchState: StudentLaunchState?
    @State private var projectToOpenFromLaunch: String?
    @State private var submissionRouteToOpen: WidgetRoute?
    @State private var openProjectsFromWidget = false
    @State private var showingSystemAlerts = false
    @State private var chatStore = ChatInboxStore()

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
                openProjectsFromWidget = false
                return
            }
            await prepareStudentLaunch()
            applyPendingWidgetRoute()
        }
        .onChange(of: widgetRouter.pendingRoute) { _, _ in
            applyPendingWidgetRoute()
        }
        .onChange(of: authentication.role) { _, role in
            selectedTab = .home
            if role == .student {
                studentLaunchState = nil
            } else {
                widgetRouter.clear()
                submissionRouteToOpen = nil
                openProjectsFromWidget = false
            }
        }
        .task(id: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") {
            showingSystemAlerts = false
            guard let uid = authentication.account?.id, let role = authentication.role else {
                chatStore.stop()
                systemNotifications.stop()
                return
            }
            chatStore.start(uid: uid, role: role)
            await systemNotifications.start(uid: uid, role: role)
            if systemNotifications.consumePendingAlertsOpen() {
                showingSystemAlerts = true
            }
        }
        .onChange(of: chatStore.chatAlerts.count) { _, unreadChats in
            systemNotifications.updateChatUnreadCount(unreadChats)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await systemNotifications.handleAppDidBecomeActive() }
            }
        }
        .onChange(of: systemNotifications.pendingAlertsOpen) { _, pending in
            if pending, systemNotifications.consumePendingAlertsOpen() {
                showingSystemAlerts = true
            }
        }
        .sheet(isPresented: $showingSystemAlerts) {
            NavigationStack {
                AlertsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showingSystemAlerts = false }
                        }
                    }
            }
            .environment(chatStore)
        }
        .environment(chatStore)
        .onDisappear { chatStore.stop() }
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
                    selectedTab = .home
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
            WorkspaceBackground()
            UfuqLoadingView("Checking your placement…")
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
        .background { WorkspaceBackground() }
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
        submissionRouteToOpen = route.action == .addUpdate ? route : nil
        if let projectID = route.projectID {
            openProjectsFromWidget = false
            projectToOpenFromLaunch = projectID
        } else {
            projectToOpenFromLaunch = nil
            openProjectsFromWidget = true
        }
        selectedTab = .home
    }

    private var tabs: some View {
        TabView(selection: Binding(get: { selectedTab }, set: { tab in
            guard tab != selectedTab else { return }
            postingExit.request { selectedTab = tab }
        })) {
            switch authentication.role {
            case .student:
                Tab("Home", systemImage: "house", value: AppTab.home) {
                    destination("Home") {
                        HomeView(
                            projectToOpenFromLaunch: $projectToOpenFromLaunch,
                            openProjectsFromWidget: $openProjectsFromWidget,
                            widgetSubmissionRoute: $submissionRouteToOpen
                        )
                    }
                }
                Tab("Explore", systemImage: "safari", value: AppTab.explore) { destination("Explore") { DiscoveryView() } }
            case .supervisor:
                Tab("Home", systemImage: "house", value: AppTab.home) {
                    destination("Home") {
                        SupervisorOverviewView(isDemo: false, onShowStudents: { selectedTab = .students })
                    }
                }
                Tab("Students", systemImage: "person.2", value: AppTab.students) { destination("Students") { SupervisionView(isDemo: false) } }
            case .industryPartner:
                Tab("Home", systemImage: "house", value: AppTab.home) { destination("Home") { IndustryPartnerDashboardView() } }
                Tab("Postings", systemImage: "list.bullet.rectangle", value: AppTab.postings) { destination("Postings") { PublishingView(presentation: .root) } }
            case .coordinator:
                Tab("Home", systemImage: "house", value: AppTab.home) { destination("Home") { CoordinatorView() } }
                Tab("Cohort", systemImage: "person.3", value: AppTab.cohort) { destination("Cohort") { CohortsView() } }
            case nil:
                Tab("Welcome", systemImage: "house", value: AppTab.home) { SignInView() }
            }
            if authentication.role != nil {
                Tab("Chat", systemImage: "bubble.left.and.bubble.right", value: AppTab.chat) {
                    destination("Chat") { ChatInboxView(store: chatStore) }
                }
                .badge(chatStore.unreadCount)
                Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) { destination("Profile") { ProfileView() } }
            }
        }
        .environment(postingExit)
        .environment(tabController)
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
        WorkspaceNavigation(onHome: { postingExit.request { selectedTab = .home } }) {
            if (authentication.role == .supervisor && (title == "Home" || title == "Students" || title == "Reviews")) ||
                (authentication.role == .coordinator && (title == "Home" || title == "Cohort" || title == "Structure")) {
                content()
            } else if title == "Home" || title == "Explore" || title == "Chat" ||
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
