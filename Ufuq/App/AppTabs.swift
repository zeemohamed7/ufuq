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
                Tab("Saved / alerts", systemImage: "bookmark") { WorkspaceNavigation { SavedView() } }
                Tab("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { WorkspaceNavigation { ProjectsView() } }
            case .supervisor:
                Tab("Home", systemImage: "house") { WorkspaceNavigation { StaffHomeView(role: .supervisor) } }
                Tab("Students", systemImage: "person.2") { WorkspaceNavigation { SupervisionView() } }
                Tab("Reviews", systemImage: "checkmark.bubble") { WorkspaceNavigation { ReviewsView() } }
                Tab("Meetings", systemImage: "calendar") { WorkspaceNavigation { MeetingsView() } }
            case .industryPartner:
                Tab("Home", systemImage: "house") { WorkspaceNavigation { StaffHomeView(role: .industryPartner) } }
                Tab("Listings", systemImage: "list.bullet.rectangle") { WorkspaceNavigation { PublishingView() } }
                Tab("Applicants", systemImage: "person.2") { WorkspaceNavigation { ApplicationsView() } }
                Tab("Alerts", systemImage: "bell") { WorkspaceNavigation { AlertsView() } }
            case .coordinator:
                Tab("Home", systemImage: "house") { WorkspaceNavigation { CoordinatorView() } }
                Tab("Cohorts", systemImage: "person.3") { WorkspaceNavigation { CohortsView() } }
                Tab("Structure", systemImage: "list.bullet.indent") { WorkspaceNavigation { StructureView() } }
                Tab("Alerts", systemImage: "bell") { WorkspaceNavigation { AlertsView() } }
            case nil:
                Tab("Welcome", systemImage: "house") { DemoWelcomeView() }
            }
        }
    }
}
