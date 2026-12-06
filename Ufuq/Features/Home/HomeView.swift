import SwiftUI
import UfuqModels

struct HomeView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var project: Project?
    @State private var activeProjectCount = 0
    @State private var milestones: [Milestone] = []
    @State private var loading = true
    @State private var projectError: String?
    @State private var milestoneError: String?
    @State private var selectedMilestone: Milestone?
    @State private var loadID = UUID()

    private var timeline: JourneyTimeline { JourneyTimeline(milestones: milestones) }
    private var studentName: String { authentication.account?.displayName ?? "" }
    private var initials: String {
        studentName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }

    var body: some View {
        WorkspacePage(title: "") {
            greeting
            currentProject
            nextStep
            supportCards
            applicationShortcuts
            horizon
            launchChecklist
            emptyCard("Course plan", symbol: "calendar", message: "No course plan updates")
            NavigationLink { AlertsView() } label: {
                Label("View all notifications", systemImage: "bell")
            }.buttonStyle(WorkspaceActionStyle())
        }
        .preferredColorScheme(.dark)
        .toolbar(.visible, for: .tabBar)
        .task(id: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") { await load() }
        .refreshable { await load() }
        .sheet(item: $selectedMilestone) { milestone in
            if let project {
                WorkspaceMilestonesPreview(project: project, milestones: [milestone])
                    .preferredColorScheme(.dark)
            }
        }
    }

    private var greeting: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Group {
                if initials.isEmpty { Image(systemName: "person") }
                else { Text(initials).font(.subheadline.weight(.bold)) }
            }
            .frame(width: 44, height: 44)
            .background(UfuqTheme.accent.opacity(0.25), in: Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(studentName.isEmpty ? "Welcome back" : "Hello, \(studentName)")
                    .font(JourneyAppearance.font(20, weight: .semibold, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                Text("Your student dashboard").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(UfuqTheme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 32))
    }

    private var currentProject: some View {
        UfuqCard {
            if loading && project == nil {
                cardHeading("Current project", symbol: "folder")
                ProgressView("Loading your project…")
            } else if let projectError {
                cardHeading("Current project", symbol: "folder")
                errorState("Unable to load your project", message: projectError)
            } else if let project {
                NavigationLink { ProjectWorkspaceView(project: project) } label: {
                    VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                        Text("ACTIVE PROJECT").font(.caption.weight(.bold)).foregroundStyle(UfuqTheme.gold)
                        Text(project.title)
                            .font(JourneyAppearance.font(23, weight: .semibold, relativeTo: .title2))
                        ProjectSupervisorsView(project: project)
                        actionLabel("Open project workspace")
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)

                Divider()
                if loading {
                    ProgressView("Loading journey…")
                } else if let milestoneError {
                    errorState("Unable to load journey", message: milestoneError)
                } else {
                    NavigationLink { JourneyMilestonesView(project: project) } label: {
                        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                            Text("Journey progress").font(.headline)
                            if let progress = timeline.progress {
                                JourneyPlanetarySummary(timeline: timeline)
                                    .accessibilityHidden(true)
                                ProgressView(value: progress).tint(UfuqTheme.action)
                                    .accessibilityLabel("Journey progress")
                                    .accessibilityValue(progressDescription)
                                Text(progressDescription).font(.subheadline).foregroundStyle(.secondary)
                            } else {
                                Text(milestones.isEmpty ? "No milestones assigned yet" : "No applicable stages")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            actionLabel("Open full journey")
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if activeProjectCount > 1 {
                    NavigationLink { ProjectsView() } label: {
                        actionLabel("View all projects")
                    }.buttonStyle(.plain)
                }
            } else {
                cardHeading("Current project", symbol: "folder")
                Text("No active project yet").font(.headline)
                Text("Your project and journey will appear here once you are assigned.")
                    .font(.subheadline).foregroundStyle(.secondary)
                NavigationLink { ProjectsView() } label: { actionLabel("View projects") }
                    .buttonStyle(.plain)
            }
        }
    }

    private var nextStep: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Your next step").font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.gold)
                .accessibilityAddTraits(.isHeader)
            if loading {
                ProgressView("Finding your next step…")
            } else if projectError != nil || milestoneError != nil {
                Text("Your next step couldn't be loaded.").font(.headline)
                Button("Try again") { Task { await load() } }.buttonStyle(WorkspaceActionStyle())
            } else if let current = timeline.current, project != nil {
                Text(current.stage.workspaceTitle)
                    .font(JourneyAppearance.font(20, weight: .semibold, relativeTo: .title3))
                Text("\(current.stage.workspaceName) · \(current.status.workspaceTitle)")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let due = current.dueAt {
                    Text("Due \(due.formatted(date: .abbreviated, time: .omitted))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Button { selectedMilestone = current } label: {
                    Text("View \(current.stage.summaryTitle.lowercased())")
                }.buttonStyle(UfuqPrimaryButtonStyle())
            } else {
                Text(project == nil ? "Your next step starts with a project" :
                     milestones.isEmpty ? "Your milestones will appear here" :
                     timeline.progress == nil ? "No applicable stages" : "All applicable milestones approved")
                    .font(.headline)
                Text(project == nil ? "Explore opportunities while you wait for a project assignment." : "No next step to show right now.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .glassEffect(.regular.tint(UfuqTheme.action.opacity(0.12)), in: .rect(cornerRadius: UfuqTheme.radius))
        .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border).allowsHitTesting(false) }
    }

    private var dashboardColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: UfuqTheme.contentSpacing),
              count: textSize.isAccessibilitySize ? 1 : 2)
    }

    private var supportCards: some View {
        LazyVGrid(columns: dashboardColumns, alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqCard {
                dashboardIcon("video", tint: .cyan)
                Text("Supervision call").font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.gold)
                if let project { ProjectSupervisorsView(project: project) }
                Text("No meeting scheduled").font(.headline)
                Text("Your next supervision call will appear here.")
                    .font(.subheadline).foregroundStyle(.secondary)
                NavigationLink { MeetingsView() } label: {
                    Label("View meetings", systemImage: "calendar")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
            UfuqCard {
                dashboardIcon("bubble.left", tint: UfuqTheme.gold)
                Text("New feedback").font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.gold)
                Text("No new feedback").font(.headline)
                Text("Feedback and review notes will appear here.")
                    .font(.subheadline).foregroundStyle(.secondary)
                NavigationLink { AlertsView() } label: {
                    Label("View notifications", systemImage: "envelope")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
        }
    }

    private var applicationShortcuts: some View {
        LazyVGrid(columns: dashboardColumns, alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            NavigationLink { ApplicationsView() } label: {
                shortcutCard("Applications", subtitle: "View applications", symbol: "doc.text", tint: UfuqTheme.action)
            }.buttonStyle(.plain)
            NavigationLink { SavedView() } label: {
                shortcutCard("Saved tracks", subtitle: "View saved tracks", symbol: "bookmark", tint: UfuqTheme.gold)
            }.buttonStyle(.plain)
        }
    }

    private var horizon: some View {
        UfuqCard {
            NavigationLink { AchievementsView() } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    Label("Horizon competencies", systemImage: "sparkles")
                        .font(.title3.weight(.semibold))
                    Text("Validated skills · Your growing constellation")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("No validated skills to show yet")
                        .font(.subheadline.weight(.medium)).foregroundStyle(UfuqTheme.action)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            NavigationLink { DiscoveryView() } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Explore your next opportunity")
                        .font(.caption.weight(.bold)).foregroundStyle(UfuqTheme.action)
                    Text("No recommendations yet").font(.headline)
                    Text("Browse opportunities").font(.subheadline).foregroundStyle(.secondary)
                    Image(systemName: "arrow.up.right").accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(UfuqTheme.contentSpacing)
                .background(UfuqTheme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private var launchChecklist: some View {
        NavigationLink { ProfileView() } label: {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text("Launch checklist").font(.title3.weight(.semibold))
                actionLabel("Review your profile before your next application")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(UfuqTheme.spacing)
            .glassEffect(.regular.tint(UfuqTheme.surface.opacity(0.92)).interactive(),
                         in: .rect(cornerRadius: UfuqTheme.radius))
            .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border).allowsHitTesting(false) }
        }.buttonStyle(.plain)
    }

    private func dashboardIcon(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol).font(.title3).foregroundStyle(tint)
            .frame(width: 36, height: 36)
            .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
            .accessibilityHidden(true)
    }

    private func shortcutCard(_ title: String, subtitle: String, symbol: String, tint: Color) -> some View {
        UfuqCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    dashboardIcon(symbol, tint: tint)
                    shortcutText(title, subtitle: subtitle)
                }
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    dashboardIcon(symbol, tint: tint)
                    shortcutText(title, subtitle: subtitle)
                }
            }.frame(minHeight: 60)
        }
    }

    private func shortcutText(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(subtitle).font(.subheadline.weight(.semibold))
        }
    }

    private var progressDescription: String {
        "\(timeline.approvedCount) of \(timeline.applicableCount) milestones approved"
    }

    private func cardHeading(_ title: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol).font(.title3).foregroundStyle(UfuqTheme.action)
                .frame(width: 36, height: 36)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
        }
    }

    private func emptyCard(_ title: String, symbol: String, message: String) -> some View {
        UfuqCard {
            cardHeading(title, symbol: symbol)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }.frame(maxHeight: .infinity, alignment: .top)
    }

    private func actionLabel(_ title: String) -> some View {
        HStack {
            Text(title)
            Image(systemName: "arrow.right").accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.action)
        .frame(minHeight: 44).multilineTextAlignment(.leading)
    }

    private func errorState(_ title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
            Button("Try again") { Task { await load() } }.buttonStyle(WorkspaceActionStyle())
        }
    }

    @MainActor private func load() async {
        let requestID = UUID()
        loadID = requestID
        loading = true
        project = nil
        activeProjectCount = 0
        milestones = []
        selectedMilestone = nil
        projectError = nil
        milestoneError = nil
        defer { if loadID == requestID { loading = false } }
        guard let account = authentication.account, authentication.role == .student else {
            projectError = "Sign in as a student to view your dashboard."
            return
        }
        func isCurrentRequest() -> Bool {
            !Task.isCancelled && loadID == requestID && authentication.account?.id == account.id && authentication.role == .student
        }
        let service = FirebaseProjectService()
        do {
            let records = try await service.projects(uid: account.id, role: .student)
            guard isCurrentRequest() else { return }
            // The service sorts newest first; keep the dashboard focused on the latest active assignment.
            let active = records.filter { $0.status == .active }
            activeProjectCount = active.count
            guard let currentProject = active.first else { return }
            project = currentProject
            do {
                let records = try await service.milestones(projectID: currentProject.id, uid: account.id, role: .student)
                guard isCurrentRequest() else { return }
                milestones = records
            } catch {
                guard isCurrentRequest() else { return }
                milestoneError = error.localizedDescription
            }
        } catch {
            guard isCurrentRequest() else { return }
            projectError = error.localizedDescription
        }
    }
}
