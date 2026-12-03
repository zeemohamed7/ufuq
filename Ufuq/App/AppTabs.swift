import SwiftUI
import UfuqModels

struct AppTabs: View {
    @Environment(DemoSession.self) private var session
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        TabView {
            switch authentication.role ?? session.role {
            case .student:
                Tab("Home", systemImage: "house") { destination("Home") { HomeView() } }
                Tab("Explore", systemImage: "safari") { destination("Explore") { DiscoveryView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { destination("Journey") { ProjectsView() } }
            case .supervisor:
                Tab("Overview", systemImage: "house") {
                    destination("Overview") {
                        SupervisorOverviewView(isDemo: authentication.account == nil && session.role != nil)
                    }
                }
                Tab("Students", systemImage: "person.2") { destination("Students") { SupervisionView() } }
                Tab("Reviews", systemImage: "checkmark.bubble") {
                    destination("Reviews") {
                        ReviewsView(isDemo: authentication.account == nil && session.role != nil)
                    }
                }
            case .industryPartner:
                Tab("Overview", systemImage: "house") { destination("Overview") { StaffHomeView(role: .industryPartner) } }
                Tab("Postings", systemImage: "list.bullet.rectangle") { destination("Postings") { PublishingView() } }
                Tab("Applicants", systemImage: "person.2") { destination("Applicants") { ApplicationsView() } }
            case .coordinator:
                Tab("Overview", systemImage: "house") { destination("Overview") { CoordinatorView() } }
                Tab("Cohort", systemImage: "person.3") { destination("Cohort") { CohortsView() } }
                Tab("Structure", systemImage: "list.bullet.indent") { destination("Structure") { StructureView() } }
            case nil:
                Tab("Welcome", systemImage: "house") { DemoWelcomeView() }
            }
            if authentication.role != nil || session.role != nil {
                Tab("Profile", systemImage: "person.crop.circle") { destination("Profile") { ProfileView() } }
            }
        }
    }

    @ViewBuilder
    private func destination<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        WorkspaceNavigation {
            if authentication.account != nil && title != "Profile" {
                FeaturePlaceholder(title: title, symbol: "rectangle.stack",
                    message: "You’re signed in. Live data for this feature will be connected next. Use demo mode to explore sample content.")
            } else {
                content()
            }
        }
    }
}
