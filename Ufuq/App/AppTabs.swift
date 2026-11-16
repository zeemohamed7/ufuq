import SwiftUI
import UfuqModels

struct AppTabs: View {
    @Environment(DemoSession.self) private var session

    var body: some View {
        TabView {
            switch session.role {
            case .student:
                Tab("Home", systemImage: "house") { NavigationStack { HomeView() } }
                Tab("Explore", systemImage: "safari") { NavigationStack { DiscoveryView() } }
                Tab("Projects", systemImage: "folder") { NavigationStack { ProjectsView() } }
                Tab("Saved", systemImage: "bookmark") { NavigationStack { SavedView() } }
            case .supervisor:
                Tab("Students", systemImage: "person.2") { NavigationStack { SupervisionView() } }
                Tab("Publishing", systemImage: "square.and.pencil") { NavigationStack { PublishingView() } }
                Tab("Projects", systemImage: "folder") { NavigationStack { ProjectsView() } }
            case .industryPartner:
                Tab("Publishing", systemImage: "square.and.pencil") { NavigationStack { PublishingView() } }
                Tab("Applicants", systemImage: "person.2") { NavigationStack { ApplicationsView() } }
            case .coordinator:
                Tab("Overview", systemImage: "chart.bar") { NavigationStack { CoordinatorView() } }
            case nil:
                Tab("Welcome", systemImage: "house") { DemoWelcomeView() }
            }
            Tab("Profile", systemImage: "person.crop.circle") { NavigationStack { ProfileView() } }
        }
    }
}
