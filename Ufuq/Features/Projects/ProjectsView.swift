import SwiftUI
import UfuqModels

struct ProjectsView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var projects: [Project] = []
    @State private var loading = true
    @State private var error: String?

    private var studentProject: Project? {
        let active = projects.filter { $0.status == .active }
        guard authentication.role == .student, !loading, error == nil else { return nil }
        return active.count == 1 ? active.first : projects.count == 1 ? projects.first : nil
    }

    var body: some View {
        Group {
            if let project = studentProject {
                ProjectWorkspaceView(project: project)
            } else {
                projectList
            }
        }
        .task(id: authentication.role) { await load() }
        .refreshable { await load() }
    }

    private var projectList: some View {
        WorkspacePage(title: "Projects") {
            if loading {
                ProgressView("Loading projects…").frame(maxWidth: .infinity)
            } else if let error {
                ContentUnavailableView("Unable to load projects", systemImage: "exclamationmark.triangle", description: Text(error))
                Button("Try again") { Task { await load() } }.buttonStyle(WorkspaceActionStyle())
            } else if projects.isEmpty {
                ContentUnavailableView("No projects assigned", systemImage: "folder", description: Text("Your projects will appear here once you are assigned to them."))
            } else {
                ForEach(projects) { project in
                    NavigationLink {
                        ProjectWorkspaceView(project: project)
                    } label: {
                        UfuqCard {
                            Text(project.title).font(.headline)
                            Text(project.status.rawValue.capitalized).font(.subheadline).foregroundStyle(.secondary)
                            Text("Open project workspace →").font(.subheadline).foregroundStyle(UfuqTheme.action)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    @MainActor private func load() async {
        projects = []; error = nil; loading = true
        defer { loading = false }
        guard let account = authentication.account, let role = authentication.role else {
            error = "Sign in to view your projects."; return
        }
        do {
            let result = try await FirebaseProjectService().projects(uid: account.id, role: role)
            guard authentication.account?.id == account.id, authentication.role == role else { return }
            projects = result
        } catch { self.error = error.localizedDescription }
    }
}

struct ProjectWorkspaceView: View {
    let project: Project
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var milestones: [Milestone] = []
    @State private var loading = true
    @State private var error: String?
    @State private var unavailable: String?
    @State private var showingMilestones = false

    private var timeline: JourneyTimeline { JourneyTimeline(milestones: milestones) }
    private var current: Milestone? { timeline.current }

    var body: some View {
        WorkspacePage(title: "Project workspace") {
            Text(project.title).font(.headline)
            if authentication.role == .student && !loading && error == nil {
                NavigationLink { JourneyMilestonesView(project: project) } label: {
                    JourneySummaryCard(projectTitle: project.title,
                                       studentName: authentication.account?.displayName ?? "",
                                       timeline: timeline, actionTitle: "Open journey map →")
                }.buttonStyle(.plain)
            }
            UfuqCard {
                if loading {
                    ProgressView("Loading milestones…")
                } else if let error {
                    Text("Unable to load milestones").font(.subheadline.weight(.semibold))
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Try again") { Task { await loadMilestones() } }
                } else if milestones.isEmpty {
                    Text("No milestones assigned yet.").foregroundStyle(.secondary)
                } else {
                    if let current {
                        Text("CURRENT · \(current.stage.workspaceName.uppercased())")
                            .font(.caption.weight(.semibold)).foregroundStyle(JourneyAppearance.muted)
                        if let due = current.dueAt {
                            Text("Due \(due.formatted(date: .abbreviated, time: .omitted))")
                                .font(.headline)
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: context.date),
                                                                           to: Calendar.current.startOfDay(for: due)).day ?? 0
                                Text(days == 0 ? "Due today" : days > 0 ? "\(days) days remaining" : "\(-days) days overdue")
                                    .font(.subheadline).foregroundStyle(JourneyAppearance.muted)
                            }
                        }
                        Text(current.status.workspaceTitle).font(.subheadline)
                        if !current.instructions.isEmpty { Text(current.instructions).font(.subheadline) }
                        if let url = current.moodleURL, url.scheme == "https" {
                            Link("Go to Moodle", destination: url).buttonStyle(WorkspaceActionStyle(primary: true))
                        }
                    }
                    if authentication.role != .student {
                        Button("View milestones and evidence requirements") { showingMilestones = true }
                            .buttonStyle(WorkspaceActionStyle())
                    }
                    if current == nil {
                        Text(timeline.progress == nil ? "No applicable stages" : "All applicable milestones approved")
                    }
                }
            }
            WorkspaceSection(title: "Your team") {
                UfuqCard {
                    Text("Team details are not available yet.").foregroundStyle(.secondary)
                }
            }.padding(.top, 16)
            WorkspaceSection(title: "Activity") {
                Text("Activity history is not available yet.").font(.subheadline).foregroundStyle(.secondary)
            }.padding(.top, 16)
            WorkspaceSection(title: "Quick actions") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                    action("Microsoft Teams", icon: "person.3.fill", tint: UfuqTheme.action)
                    action("Project discussion", icon: "bubble.left.and.bubble.right", tint: .yellow)
                    action("Report a blocker", icon: "flag.fill", tint: .red)
                    action("Project brief", icon: "doc", tint: .blue)
                }.buttonStyle(.plain)
            }
        }
        .preferredColorScheme(.dark)
        .toolbar(.visible, for: .tabBar)
        .task(id: project.id) { await loadMilestones() }
        .refreshable { await loadMilestones() }
        .sheet(isPresented: $showingMilestones) { WorkspaceMilestonesPreview(project: project, milestones: milestones) }
        .alert(unavailable ?? "Unavailable", isPresented: Binding(get: { unavailable != nil }, set: { if !$0 { unavailable = nil } })) {
            Button("OK", role: .cancel) { unavailable = nil }
        } message: { Text("This feature is not connected yet. No information has been saved or sent.") }
    }

    private func action(_ title: String, icon: String, tint: Color) -> some View {
        Button { unavailable = title } label: { WorkspaceActionTile(title: title, icon: icon, tint: tint) }
    }

    @MainActor private func loadMilestones() async {
        milestones = []; error = nil; loading = true
        defer { loading = false }
        guard let account = authentication.account, let role = authentication.role else {
            error = "Sign in to view milestones."; return
        }
        do { milestones = try await FirebaseProjectService().milestones(projectID: project.id, uid: account.id, role: role) }
        catch { self.error = error.localizedDescription }
    }
}

private struct WorkspaceActionTile: View {
    let title: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: icon).font(.title2).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 144, alignment: .topLeading)
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border) }
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
    }
}
