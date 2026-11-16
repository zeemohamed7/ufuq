import SwiftUI
import UfuqModels

struct AppTabs: View {
    @Environment(DemoSession.self) private var session

    var body: some View {
        TabView {
            switch session.role {
            case .student:
                Tab("Home", systemImage: "house") { WorkspaceNavigation { HomeView() } }
                Tab("Explore", systemImage: "safari") { WorkspaceNavigation { DiscoveryView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { WorkspaceNavigation { ProjectsView() } }
            case .supervisor:
                Tab("Overview", systemImage: "house") { WorkspaceNavigation { StaffHomeView(role: .supervisor) } }
                Tab("Students", systemImage: "person.2") { WorkspaceNavigation { SupervisionView() } }
                Tab("Reviews", systemImage: "checkmark.bubble") { WorkspaceNavigation { ReviewsView() } }
            case .industryPartner:
                Tab("Overview", systemImage: "house") { WorkspaceNavigation { StaffHomeView(role: .industryPartner) } }
                Tab("Postings", systemImage: "list.bullet.rectangle") { WorkspaceNavigation { PublishingView() } }
                Tab("Applicants", systemImage: "person.2") { WorkspaceNavigation { ApplicationsView() } }
            case .coordinator:
                Tab("Overview", systemImage: "house") { WorkspaceNavigation { CoordinatorView() } }
                Tab("Cohort", systemImage: "person.3") { WorkspaceNavigation { CohortsView() } }
                Tab("Structure", systemImage: "list.bullet.indent") { WorkspaceNavigation { StructureView() } }
            case nil:
                Tab("Welcome", systemImage: "house") { DemoWelcomeView() }
            }
            if session.role != nil {
                Tab("Profile", systemImage: "person.crop.circle") { WorkspaceNavigation { ProfileView() } }
            }
        }
    }
}
