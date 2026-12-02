import SwiftUI
import UfuqModels

struct AppTabs: View {
    @Environment(DemoSession.self) private var session
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        TabView {
            switch authentication.role {
            case .student:
                Tab("Home", systemImage: "house") { destination("Home") { HomeView() } }
                Tab("Explore", systemImage: "safari") { destination("Explore") { DiscoveryView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { destination("Journey") { ProjectsView() } }
            case .supervisor:
                Tab("Overview", systemImage: "house") { destination("Overview") { StaffHomeView(role: .supervisor) } }
                Tab("Students", systemImage: "person.2") { destination("Students") { SupervisionView() } }
                Tab("Reviews", systemImage: "checkmark.bubble") { destination("Reviews") { ReviewsView() } }
            case .industryPartner:
                Tab("Overview", systemImage: "house") { destination("Overview") { StaffHomeView(role: .industryPartner) } }
                Tab("Postings", systemImage: "list.bullet.rectangle") { destination("Postings") { PublishingView() } }
                Tab("Applicants", systemImage: "person.2") { destination("Applicants") { ApplicationsView() } }
            case .coordinator:
                Tab("Overview", systemImage: "house") { destination("Overview") { CoordinatorView() } }
                Tab("Cohort", systemImage: "person.3") { destination("Cohort") { CohortsView() } }
                Tab("Structure", systemImage: "list.bullet.indent") { destination("Structure") { StructureView() } }
            case nil:
                Tab("Welcome", systemImage: "house") { SignInView() }
            }
            if authentication.role != nil {
                Tab("Profile", systemImage: "person.crop.circle") { destination("Profile") { ProfileView() } }
            }
        }
    }

    @ViewBuilder
    private func destination<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        WorkspaceNavigation {
            if title == "Profile" {
                ProfileView()
            } else if title == "Journey" || (title == "Overview" && authentication.role != .coordinator) {
                ProjectsView()
            } else {
                FeaturePlaceholder(title: title, symbol: "rectangle.stack",
                    message: "This feature is not available yet.")
            }
        }
    }
}
