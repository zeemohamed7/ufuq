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
                Tab("Saved / alerts", systemImage: "bookmark") { NavigationStack { SavedView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { NavigationStack { ProjectsView() } }
            case .supervisor:
                Tab("Home", systemImage: "house") { NavigationStack { StaffHomeView(role: .supervisor) } }
                Tab("Students", systemImage: "person.2") { NavigationStack { SupervisionView() } }
                Tab("Reviews", systemImage: "checkmark.bubble") { NavigationStack { ReviewsView() } }
                Tab("Meetings", systemImage: "calendar") { NavigationStack { MeetingsView() } }
            case .industryPartner:
                Tab("Home", systemImage: "house") { NavigationStack { StaffHomeView(role: .industryPartner) } }
                Tab("Listings", systemImage: "list.bullet.rectangle") { NavigationStack { PublishingView() } }
                Tab("Applicants", systemImage: "person.2") { NavigationStack { ApplicationsView() } }
                Tab("Alerts", systemImage: "bell") { NavigationStack { AlertsView() } }
            case .coordinator:
                Tab("Home", systemImage: "house") { NavigationStack { CoordinatorView() } }
                Tab("Cohorts", systemImage: "person.3") { NavigationStack { CohortsView() } }
                Tab("Structure", systemImage: "list.bullet.indent") { NavigationStack { StructureView() } }
                Tab("Alerts", systemImage: "bell") { NavigationStack { AlertsView() } }
            case nil:
                Tab("Welcome", systemImage: "house") { DemoWelcomeView() }
            }
            Tab("Profile", systemImage: "person.crop.circle") { NavigationStack { ProfileView() } }
        }
    }
}
