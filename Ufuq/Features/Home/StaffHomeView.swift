import SwiftUI
import UfuqModels

struct StaffHomeView: View {
    let role: UserRole
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var applicantCount: Int?
    @State private var applicantError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text(role.title).font(.title2.bold())

                if role == .industryPartner {
                    NavigationLink { ApplicationsView() } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Applicants").font(.subheadline)
                                Text(applicantCount.map(String.init) ?? "—")
                                    .font(.title.bold()).monospacedDigit()
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .padding(UfuqTheme.spacing)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .ufuqGlass(interactive: true)
                    }
                    .buttonStyle(.plain)
                    if let applicantError {
                        Text(applicantError).font(.footnote).foregroundStyle(.secondary)
                    }
                }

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
        .navigationTitle("Home")
        .task(id: authentication.account?.id) { await loadApplicants() }
        .refreshable { await loadApplicants() }
    }

    private func loadApplicants() async {
        guard role == .industryPartner, let account = authentication.account else { return }
        let store = PublisherApplicationsViewModel(account: account)
        await store.load()
        guard authentication.account?.id == account.id, authentication.role == role else { return }
        applicantError = store.errorMessage
        applicantCount = store.errorMessage == nil ? store.applications.count : nil
    }
}
