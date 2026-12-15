import SwiftUI
import UfuqModels

struct AppTabs: View {
    @Environment(AuthenticatedSession.self) private var authentication

    @State private var selectedTab = 0
    @State private var postingExit = OpportunityExitGuard()

    var body: some View {
        TabView(selection: Binding(get: { selectedTab }, set: { tab in
            guard tab != selectedTab else { return }
            postingExit.request { selectedTab = tab }
        })) {
            switch authentication.role {
            case .student:
                Tab("Home", systemImage: "house", value: 0) { destination("Home") { HomeView() } }
                Tab("Explore", systemImage: "safari", value: 1) { destination("Explore") { DiscoveryView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath", value: 2) { destination("Journey") { ProjectsView() } }
            case .supervisor:
                Tab("Overview", systemImage: "house", value: 0) { destination("Overview") { SupervisorOverviewView(isDemo: false) } }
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

    @ViewBuilder
    private func destination<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        WorkspaceNavigation(onHome: { postingExit.request { selectedTab = 0 } },
                            showNotifications: !(authentication.role == .student && title == "Home")) {
            if (authentication.role == .supervisor && (title == "Overview" || title == "Students" || title == "Reviews")) ||
                (authentication.role == .coordinator && (title == "Overview" || title == "Cohort" || title == "Structure")) {
                content()
            } else if title == "Home" || title == "Explore" ||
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
            } else if title == "Journey" || (title == "Overview" && authentication.role != .coordinator) {
                ProjectsView()
            } else {
                FeaturePlaceholder(title: title, symbol: "rectangle.stack",
                    message: "This feature is not available yet.")
            }
        }
    }
}
