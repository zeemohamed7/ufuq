import SwiftUI
import UfuqModels

struct StaffHomeView: View {
    let role: UserRole

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text(role.title).font(.title2.bold())

                VStack(alignment: .leading, spacing: 0) {
                    Text(role == .supervisor ? "Project tools" : "Placement tools")
                        .font(.title2.bold()).padding(.bottom, UfuqTheme.compactSpacing)
                    if role == .supervisor || role == .industryPartner {
                        NavigationLink { MeetingsView() } label: {
                            WorkspaceRow(title: "Meetings", subtitle: "View meetings and invitations.", symbol: "calendar")
                        }.buttonStyle(.plain)
                        Divider()
                    }
                    NavigationLink { ProjectsView() } label: {
                        WorkspaceRow(title: "Project workspaces", subtitle: "Open project and collaboration tools.", symbol: "folder")
                    }.buttonStyle(.plain)
                }
            }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
        }
        .background { WorkspaceBackground() }
        .navigationTitle("Overview")
    }
}
