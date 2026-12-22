import SwiftUI
import UfuqModels

enum AppTab: Hashable {
    case home, explore, journey, students, reviews, postings, applicants, cohort, structure, chat, profile
}

struct AppTabs: View {
    @Environment(AuthenticatedSession.self) private var authentication

    @State private var selectedTab: AppTab = .home
    @State private var postingExit = OpportunityExitGuard()
    @State private var studentLaunchState: StudentLaunchState?
    @State private var projectToOpenFromLaunch: String?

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
            await prepareStudentLaunch()
        }
        .onChange(of: authentication.role) { _, role in
            selectedTab = .home
            if role == .student { studentLaunchState = nil }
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
                    selectedTab = .home
                    studentLaunchState = StudentLaunchState(accountID: accountID, outcome: .ready)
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

    private var tabs: some View {
        TabView(selection: Binding(get: { selectedTab }, set: { tab in
            guard tab != selectedTab else { return }
            postingExit.request { selectedTab = tab }
        })) {
            switch authentication.role {
            case .student:
                Tab("Home", systemImage: "house", value: AppTab.home) { destination("Home") { HomeView(projectToOpenFromLaunch: $projectToOpenFromLaunch) } }
                Tab("Explore", systemImage: "safari", value: AppTab.explore) { destination("Explore") { DiscoveryView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath", value: AppTab.journey) {
                    destination("Journey") { ProjectsView(initialProjectID: projectToOpenFromLaunch, presentation: .root) }
                }
            case .supervisor:
                Tab("Home", systemImage: "house", value: AppTab.home) {
                    destination("Home") {
                        SupervisorOverviewView(isDemo: false, onShowStudents: { selectedTab = .students })
                    }
                }
                Tab("Students", systemImage: "person.2", value: AppTab.students) { destination("Students") { SupervisionView(isDemo: false) } }
                Tab("Reviews", systemImage: "checkmark.bubble", value: AppTab.reviews) { destination("Reviews") { ReviewsView(isDemo: false) } }
            case .industryPartner:
                Tab("Home", systemImage: "house", value: AppTab.home) { destination("Home") { StaffHomeView(role: .industryPartner) } }
                Tab("Postings", systemImage: "list.bullet.rectangle", value: AppTab.postings) { destination("Postings") { PublishingView() } }
                Tab("Applicants", systemImage: "person.2", value: AppTab.applicants) { destination("Applicants") { ApplicationsView() } }
            case .coordinator:
                Tab("Home", systemImage: "house", value: AppTab.home) { destination("Home") { CoordinatorView() } }
                Tab("Cohort", systemImage: "person.3", value: AppTab.cohort) { destination("Cohort") { CohortsView() } }
                Tab("Structure", systemImage: "list.bullet.indent", value: AppTab.structure) { destination("Structure") { StructureView() } }
            case nil:
                Tab("Welcome", systemImage: "house", value: AppTab.home) { SignInView() }
            }
            if authentication.role != nil {
                Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) { destination("Profile") { ProfileView() } }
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
        WorkspaceNavigation(onHome: { postingExit.request { selectedTab = .home } },
                            showNotifications: !(authentication.role == .student && title == "Home"),
                            showBranding: title != "Journey" &&
                                !(authentication.role == .supervisor && title == "Home") &&
                                !(authentication.role == .coordinator && ["Home", "Cohort", "Structure"].contains(title))) {
            if (authentication.role == .supervisor && (title == "Home" || title == "Students" || title == "Reviews")) ||
                (authentication.role == .coordinator && (title == "Home" || title == "Cohort" || title == "Structure")) {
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
