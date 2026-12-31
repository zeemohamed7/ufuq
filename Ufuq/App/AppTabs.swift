import SwiftUI
import FirebaseFirestore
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


/// Tracks the server-confirmed placement and follows its current project access.
@MainActor
@Observable
private final class StudentPlacementTabStore {
    private(set) var project: Project?
    private var placementError: String?
    private var projectError: String?
    var listenerError: String? { placementError ?? projectError }
    @ObservationIgnored private var placementListener: ListenerRegistration?
    @ObservationIgnored private var projectListener: ListenerRegistration?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var observedProjectID: String?
    @ObservationIgnored private var studentID: String?

    func start(studentID: String, initialProjects: [Project]) {
        stop()
        self.studentID = studentID
        project = PlacementOnboarding.nextUnacknowledgedProject(
            from: initialProjects, studentID: studentID, acknowledgedProjectIDs: [])
        if let project { observeProject(project.id, studentID: studentID) }
        observePlacement(studentID: studentID)
    }

    func retry() {
        guard let studentID else { return }
        generation = UUID()
        placementListener?.remove()
        placementListener = nil
        projectListener?.remove()
        projectListener = nil
        observedProjectID = nil
        if let project { observeProject(project.id, studentID: studentID) }
        observePlacement(studentID: studentID)
    }

    private func observePlacement(studentID: String) {
        let session = generation
        placementListener = Firestore.firestore().collection("activePlacements").document(studentID)
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.generation == session else { return }
                    if let error {
                        if self.isAccessDenied(error) {
                            self.clearProjectAccess()
                            self.placementError = nil
                        } else {
                            self.placementError = "Couldn’t refresh placement access. Retry to check your current Journey."
                        }
                        return
                    }
                    guard let snapshot, !snapshot.metadata.isFromCache,
                          !snapshot.metadata.hasPendingWrites else { return }
                    self.placementError = nil
                    if let id = snapshot.get("projectID") as? String, !id.isEmpty, !id.contains("/") {
                        self.observeProject(id, studentID: studentID)
                    } else if snapshot.exists {
                        self.clearProjectAccess()
                        self.placementError = "We couldn’t verify your placement. Retry to check your current Journey."
                    }
                    // Older valid placements may not have a pointer. Their project
                    // listener still checks status, membership and live permissions.
                }
            }
    }

    private func observeProject(_ id: String, studentID: String) {
        guard observedProjectID != id else { return }
        projectListener?.remove()
        observedProjectID = id
        projectError = nil
        if project?.id != id { project = nil }
        let session = generation
        projectListener = Firestore.firestore().collection("projects").document(id)
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.generation == session, self.observedProjectID == id else { return }
                    if let error {
                        if self.isAccessDenied(error) {
                            self.clearProjectAccess()
                            self.projectError = nil
                        } else {
                            self.projectError = "Couldn’t refresh placement access. Retry to check your current Journey."
                        }
                        return
                    }
                    guard let snapshot, !snapshot.metadata.isFromCache,
                          !snapshot.metadata.hasPendingWrites else { return }
                    guard snapshot.exists else {
                        self.clearProjectAccess()
                        return
                    }
                    guard let current = try? snapshot.data(as: Project.self), current.id == id else {
                        self.projectError = "We couldn’t verify your placement. Retry to check your current Journey."
                        return
                    }
                    guard current.status == .active, current.studentIDs.contains(studentID) else {
                        self.clearProjectAccess()
                        return
                    }
                    self.projectError = nil
                    self.project = current
                }
            }
    }

    private func isAccessDenied(_ error: Error) -> Bool {
        let firestoreError = error as NSError
        return firestoreError.domain == FirestoreErrorDomain &&
            firestoreError.code == FirestoreErrorCode.permissionDenied.rawValue
    }

    private func clearProjectAccess() {
        projectListener?.remove()
        projectListener = nil
        observedProjectID = nil
        project = nil
        placementError = nil
        projectError = nil
    }

    func stop() {
        generation = UUID()
        placementListener?.remove(); placementListener = nil
        projectListener?.remove(); projectListener = nil
        observedProjectID = nil
        studentID = nil
        placementError = nil
        projectError = nil
        project = nil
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
    @State private var studentPlacement = StudentPlacementTabStore()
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
            studentPlacement.stop()
            if role == .student {
                studentLaunchState = nil
            } else {
                widgetRouter.clear()
                submissionRouteToOpen = nil
                openProjectsFromWidget = false
            }
        }
        .onChange(of: studentPlacement.project?.id) { _, projectID in
            guard authentication.role == .student else { return }
            if projectID != nil, selectedTab == .explore { selectedTab = .journey }
            if projectID == nil, selectedTab == .journey { selectedTab = .explore }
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
        .modifier(UfuqSuccessHost(sessionKey: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")"))
        .onDisappear { chatStore.stop(); studentPlacement.stop() }
    }

    @ViewBuilder private var studentLaunchContent: some View {
        if let accountID = authentication.account?.id,
           let state = studentLaunchState,
           state.accountID == accountID {
            switch state.outcome {
            case .checking:
                launchLoading
            case .onboarding(let project):
                PlacementOnboardingView(project: project) { _ in
                    projectToOpenFromLaunch = nil
                    selectedTab = .journey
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
            UfuqPageLoadingView()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Loading placement")
        }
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
    }

    @MainActor
    private func applyPendingWidgetRoute() {
        guard authentication.role == .student,
              let state = studentLaunchState,
              case .ready = state.outcome,
              let route = widgetRouter.consume() else {
            return
        }
        if route.action == .viewProgress {
            submissionRouteToOpen = nil
            projectToOpenFromLaunch = nil
            openProjectsFromWidget = false
            selectedTab = studentPlacement.project == nil ? .explore : .journey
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

    @Environment(\.accessibilityReduceMotion) private var reduced

    private func tabLabel(_ title: LocalizedStringKey, _ icon: String, _ tab: AppTab) -> some View {
        Label(title, systemImage: icon)
            .symbolEffect(.bounce, value: !reduced && selectedTab == tab)
    }

    private var tabs: some View {
        TabView(selection: Binding(get: { selectedTab }, set: { tab in
            guard tab != selectedTab else { return }
            postingExit.request { selectedTab = tab }
        })) {
            switch authentication.role {
            case .student:
                Tab(value: AppTab.home) {
                    destination("Home") {
                        HomeView(
                            projectToOpenFromLaunch: $projectToOpenFromLaunch,
                            openProjectsFromWidget: $openProjectsFromWidget,
                            widgetSubmissionRoute: $submissionRouteToOpen
                        )
                    }
                } label: { tabLabel("Home", "house", .home) }
                if let project = studentPlacement.project {
                    Tab(value: AppTab.journey) {
                        destination("Journey") {
                            PlacementOnboardingView.PlacementJourneyEntryView(project: project, presentation: .root)
                                .id(project.id)
                        }
                    } label: { tabLabel("Journey", "point.topleft.down.to.point.bottomright.curvepath", .journey) }
                } else {
                    Tab(value: AppTab.explore) { destination("Explore") { DiscoveryView() } } label: { tabLabel("Explore", "safari", .explore) }
                }
            case .supervisor:
                Tab(value: AppTab.home) {
                    destination("Home") {
                        SupervisorOverviewView(isDemo: false, onShowStudents: { selectedTab = .students })
                    }
                } label: { tabLabel("Home", "house", .home) }
                Tab(value: AppTab.students) { destination("Students") { SupervisionView(isDemo: false) } } label: { tabLabel("Students", "person.2", .students) }
            case .industryPartner:
                Tab(value: AppTab.home) { destination("Home") { IndustryPartnerDashboardView() } } label: { tabLabel("Home", "house", .home) }
                Tab(value: AppTab.postings) { destination("Postings") { PublishingView(presentation: .root) } } label: { tabLabel("Postings", "list.bullet.rectangle", .postings) }
            case .coordinator:
                Tab(value: AppTab.home) { destination("Home") { CoordinatorView() } } label: { tabLabel("Home", "house", .home) }
                Tab(value: AppTab.cohort) { destination("Cohort") { CohortsView() } } label: { tabLabel("Cohort", "person.3", .cohort) }
            case nil:
                Tab(value: AppTab.home) { SignInView() } label: { tabLabel("Welcome", "house", .home) }
            }
            if authentication.role != nil {
                Tab(value: AppTab.chat) {
                    destination("Chat") { ChatInboxView(store: chatStore) }
                } label: { tabLabel("Chat", "bubble.left.and.bubble.right", .chat) }
                .badge(chatStore.unreadCount)
                Tab(value: AppTab.profile) { destination("Profile") { ProfileView() } } label: { tabLabel("Profile", "person.crop.circle", .profile) }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if authentication.role == .student, let listenerError = studentPlacement.listenerError {
                UfuqFeedback(kind: .warning, message: listenerError) {
                    studentPlacement.retry()
                }
                .padding(.horizontal, UfuqTheme.spacing)
                .padding(.vertical, UfuqTheme.compactSpacing)
                .background(UfuqTheme.background)
            }
        }
        // Retain dashboard state on back navigation only within this signed-in session.
        .id(authentication.account?.id)
        .sensoryFeedback(.selection, trigger: selectedTab)
        .environment(postingExit)
        .environment(tabController)
        .ufuqConfirmation("Unsaved changes", isPresented: Binding(
            get: { postingExit.pending != nil }, set: { if !$0 { postingExit.pending = nil } }), cancelTitle: "Keep editing") {
            Button("Discard unsaved changes and leave", role: .destructive) { postingExit.leave() }
                .disabled(postingExit.saving)
        } message: {
            Text(postingExit.saving ? "Your draft is saving. Wait for it to finish before leaving." : "Your latest changes have not been saved. Stay to save or retry.")
        }
    }

    @MainActor private func prepareStudentLaunch() async {
        guard authentication.role == .student, let account = authentication.account else {
            studentPlacement.stop()
            return
        }
        studentPlacement.stop()
        studentLaunchState = StudentLaunchState(accountID: account.id, outcome: .checking)
        projectToOpenFromLaunch = nil
        do {
            let projects = try await FirebaseProjectService().projects(uid: account.id, role: .student)
            guard !Task.isCancelled, authentication.account?.id == account.id,
                  authentication.role == .student else { return }
            studentPlacement.start(studentID: account.id, initialProjects: projects)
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
            studentLaunchState = StudentLaunchState(
                accountID: account.id,
                outcome: .failed("We couldn’t check your placement. Check your connection and try again.")
            )
        }
    }

    @ViewBuilder
    private func destination<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        WorkspaceNavigation(onHome: { postingExit.request { selectedTab = .home } }, showsNotifications: title != "Chat") {
            if (authentication.role == .supervisor && (title == "Home" || title == "Students" || title == "Reviews")) ||
                (authentication.role == .coordinator && (title == "Home" || title == "Cohort" || title == "Structure")) {
                content()
            } else if title == "Home" || title == "Explore" || title == "Journey" || title == "Chat" ||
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
