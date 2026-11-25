import SwiftUI
import UfuqModels

struct StaffHomeView: View {
    let role: UserRole

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text("Demo workspace").font(.subheadline).foregroundStyle(.secondary)
                Text(role.title).font(.title2.bold())
                Text("Preview your tools. Sample content is available during this session.")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 0) {
                    Text(role == .supervisor ? "Project tools" : "Placement tools")
                        .font(.title2.bold()).padding(.bottom, UfuqTheme.compactSpacing)
                    if role == .supervisor {
                        NavigationLink { MeetingsView() } label: {
                            WorkspaceRow(title: "Meetings", subtitle: "Open supervision meeting tools.", symbol: "calendar")
                        }.buttonStyle(.plain)
                        Divider()
                        NavigationLink { PublishingView() } label: {
                            WorkspaceRow(title: "Manage opportunities", subtitle: "Open your opportunity postings.", symbol: "square.and.pencil")
                        }.buttonStyle(.plain)
                        Divider()
                    }
                    NavigationLink { ProjectsView() } label: {
                        WorkspaceRow(title: "Project workspaces", subtitle: "Open project and collaboration tools.", symbol: "folder")
                    }.buttonStyle(.plain)
                }
            }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
        }
        .background(UfuqTheme.background)
        .navigationTitle("Overview")
    }
}
