import SwiftUI
import UfuqModels

struct StaffHomeView: View {
    let role: UserRole
    var body: some View {
        List {
            Section(role.title) {
                Text("Demo workspace").font(.headline)
                Text("Use the tabs to explore your role’s workspace.").foregroundStyle(.secondary)
            }
            if role == .supervisor {
                Section("Project tools") {
                    NavigationLink("Meetings") { MeetingsView() }
                    NavigationLink("Manage opportunities") { PublishingView() }
                    NavigationLink("Project workspaces") { ProjectsView() }
                }
            } else {
                Section("Placement tools") {
                    NavigationLink("Project workspaces") { ProjectsView() }
                }
            }
        }.scrollContentBackground(.hidden).background(UfuqTheme.background).navigationTitle("Overview")
    }
}
