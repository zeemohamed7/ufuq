import SwiftUI
import FirebaseFirestore
import UfuqModels

struct HomeView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var programme = ""
    @State private var project: Project?
    @State private var activeProjectCount = 0
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var loading = true
    @State private var projectError: String?
    @State private var milestoneError: String?
    @State private var selectedMilestone: Milestone?
    @State private var loadID = UUID()
    @State private var profile: StudentProfile?
    @State private var profileChecked = false

    private var studentName: String { authentication.account?.displayName ?? "" }
    private let supportingText = Color(red: 0.76, green: 0.79, blue: 0.86)
    private var initials: String {
        studentName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }

    var body: some View {
        WorkspacePage(title: "") {
            greeting
            currentProject
            if showLaunchChecklist { launchChecklist }
            supportCards
            applicationShortcuts
            horizon
            emptyCard("Course plan", symbol: "calendar", message: "No course plan updates")
            NavigationLink { AlertsView() } label: {
                Label("View all notifications", systemImage: "bell")
            }.buttonStyle(WorkspaceActionStyle())
        }
        .toolbar(.visible, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { greetingActions }
                .sharedBackgroundVisibility(.hidden)
        }
        .task(id: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") { await load() }
        .task(id: authentication.account?.id) { await loadProgramme() }
        .refreshable { await load(); await loadProgramme() }
        .sheet(item: $selectedMilestone) { milestone in
            if let project {
                WorkspaceMilestonesPreview(project: project, milestones: [milestone], timeline: timeline)
            }
        }
    }

    private var greeting: some View {
        greetingText
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
    }

    private var greetingText: some View {
        VStack(alignment: .leading, spacing: 6) {
            let firstName = studentName.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
            Text(firstName.isEmpty ? "Welcome Back" : "Hi, \(firstName)")
                .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text((programme.isEmpty ? "" : programme + " · ") + context.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.subheadline).foregroundStyle(supportingText)
            }
        }
    }

    private var greetingActions: some View {
        HStack(spacing: 12) {
            NavigationLink { AlertsView() } label: {
                Image(systemName: "bell").font(.title2)
                    .frame(width: 48, height: 48)
                    .overlay { Circle().stroke(UfuqTheme.action.opacity(0.3), lineWidth: 1.5) }
            }.accessibilityLabel("Notifications")
            NavigationLink { ProfileView() } label: {
                Group {
                    if initials.isEmpty { Image(systemName: "person.fill") }
                    else { Text(initials.uppercased()).font(.headline.bold()) }
                }
                .foregroundStyle(.white).frame(width: 48, height: 48)
                .background(Color(red: 0.40, green: 0.29, blue: 0.78), in: Circle())
            }.accessibilityLabel("Your profile")
        }.buttonStyle(.plain)
    }

    private func loadProgramme() async {
        programme = ""
        profile = nil
        profileChecked = false
        guard FirebaseBootstrap.status == .ready, authentication.role == .student,
              let uid = authentication.account?.id else { return }
        do {
            let document = try await Firestore.firestore().collection("studentProfiles").document(uid).getDocument(source: .server)
            guard !Task.isCancelled, authentication.account?.id == uid, authentication.role == .student else { return }
            programme = (document.data()?["programme"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            profile = document.exists ? try? document.data(as: StudentProfile.self) : nil
            profileChecked = true
        } catch {
            // The greeting/date remains usable when optional programme data cannot load.
        }
    }

    private var currentProject: some View {
        VStack(alignment: .leading, spacing: 20) {
            if loading && project == nil {
                cardHeading("Current Project", symbol: "folder")
                ProgressView("Loading your project…")
            } else if let projectError {
                errorState("Unable to Load Your Project", message: projectError)
            } else if let project {
                if loading {
                    Text(project.title).font(.title2.bold())
                    ProgressView("Loading your next milestone…")
                } else if let milestoneError {
                    Text(project.title).font(.title2.bold())
                    errorState("Unable to Load Journey", message: milestoneError)
                } else {
                    if let current = timeline.current {
                        milestoneHeading(current)
                        Text(timeline.title(for: current.stage) ?? current.stage.workspaceTitle)
                            .font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Text(project.title + milestonePosition(current))
                            .font(.headline).foregroundStyle(supportingText)
                    } else {
                        Text("ACTIVE PROJECT").font(.subheadline.bold()).foregroundStyle(UfuqTheme.gold)
                        Text(project.title).font(.title.bold())
                        Text(timeline.nodes.isEmpty ? "No milestones assigned yet" :
                             timeline.hasUnassignedStages ? "Awaiting milestone assignment" : timeline.progress == nil ? "No applicable stages" : "All applicable milestones approved")
                            .font(.subheadline).foregroundStyle(supportingText)
                    }
                    NavigationLink { PlacementOnboardingView.PlacementJourneyEntryView(project: project) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            JourneyPlanetarySummary(timeline: timeline).accessibilityHidden(true)
                            HStack {
                                Text(progressDescription)
                                Spacer(minLength: 8)
                                Image(systemName: "arrow.up.right").accessibilityHidden(true)
                            }.font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("Open full journey")
                    if let current = timeline.current {
                        Button { selectedMilestone = current } label: {
                            Text("View \((timeline.title(for: current.stage) ?? current.stage.summaryTitle).lowercased())")
                        }.buttonStyle(HomeActionButtonStyle(emphasis: .primary))
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) {
                        journeyLink(project)
                        Spacer(minLength: 0)
                        advisorLabel(project)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        journeyLink(project)
                        advisorLabel(project)
                    }
                }
                if activeProjectCount > 1 {
                    NavigationLink { ProjectsView() } label: { actionLabel("View all projects") }.buttonStyle(.plain)
                }
            } else {
                cardHeading("Current Project", symbol: "folder")
                Text("No Active Project Yet").font(.headline)
                Text("Your project and journey will appear here once you are assigned.")
                    .font(.subheadline).foregroundStyle(supportingText)
                NavigationLink { ProjectsView() } label: { actionLabel("View projects") }.buttonStyle(.plain)
            }
        }
        .padding(UfuqTheme.spacing).frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 24).fill(UfuqTheme.surface)
                .overlay { RoundedRectangle(cornerRadius: 24).fill(UfuqTheme.action.opacity(0.07)) }
        }
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(UfuqTheme.action.opacity(0.3), lineWidth: 1.5).allowsHitTesting(false) }
    }

    private func milestoneHeading(_ milestone: Milestone) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let heading = milestone.status == .pendingReview ? "IN REVIEW" : "NEXT UP"
            let due = milestone.dueAt.map { " · DUE " + $0.formatted(.dateTime.day().month(.abbreviated)).uppercased() } ?? ""
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(heading + due)
                    Spacer(minLength: 0)
                    Text(deadlineDescription(milestone, now: context.date))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(heading + due)
                    Text(deadlineDescription(milestone, now: context.date))
                }
            }.font(.subheadline.bold()).foregroundStyle(UfuqTheme.gold)
        }
    }

    private func deadlineDescription(_ milestone: Milestone, now: Date) -> String {
        guard milestone.status != .pendingReview else { return "Awaiting review" }
        guard let due = milestone.dueAt else { return "No due date" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now),
                                                   to: Calendar.current.startOfDay(for: due)).day ?? 0
        if days < 0 { return "\(-days) \(days == -1 ? "day" : "days") overdue" }
        if days == 0 { return "Due today" }
        return "\(days) \(days == 1 ? "day" : "days") left"
    }

    private func milestonePosition(_ milestone: Milestone) -> String {
        let applicable = timeline.nodes.filter { $0.milestone?.status != .notApplicable }
        guard let index = applicable.firstIndex(where: { $0.stage == milestone.stage }) else { return "" }
        return " · Milestone \(index + 1) of \(applicable.count)"
    }

    private func journeyLink(_ project: Project) -> some View {
        NavigationLink { PlacementOnboardingView.PlacementJourneyEntryView(project: project) } label: {
            actionLabel("Open CLP journey")
        }.buttonStyle(.plain)
    }

    private func advisorLabel(_ project: Project) -> some View {
        let names = Array(Set(project.supervisorIDs)).sorted().compactMap { project.supervisorDisplayName(for: $0) }
        let label = names.isEmpty ? (project.supervisorIDs.isEmpty ? "No supervisor assigned" : "Supervisor assigned") : "Supervisor: " + names.joined(separator: ", ")
        return Text(label).font(.subheadline).foregroundStyle(supportingText)
    }

    @ViewBuilder private func tilePair<Left: View, Right: View>(
        @ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right
    ) -> some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: UfuqTheme.contentSpacing) { left(); right() }
        } else {
            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) { left(); right() }
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func dashboardTile<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) { content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).stroke(UfuqTheme.border).allowsHitTesting(false) }
    }

    private var supportCards: some View {
        tilePair {
            dashboardTile {
                dashboardIcon("video", tint: .cyan)
                Text("Meetings").font(.subheadline.weight(.semibold)).foregroundStyle(.cyan)
                if let project { ProjectSupervisorsView(project: project) }

                Spacer(minLength: 0)
                NavigationLink { MeetingsView() } label: {
                    actionLabel("View meetings").frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
        } right: {
            dashboardTile {
                dashboardIcon("bubble.left", tint: UfuqTheme.gold)
                Text("Feedback").font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.gold)
                Text("No New Feedback").font(.headline)

                Spacer(minLength: 0)
                NavigationLink { AlertsView() } label: {
                    actionLabel("View feedback").frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
        }
    }

    private var applicationShortcuts: some View {
        VStack(spacing: 10) {
            NavigationLink {
                ApplicationsView()
            } label: {
                shortcutCard(
                    "Applications",
                    subtitle: "View",
                    symbol: "doc.text",
                    tint: UfuqTheme.action
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                SavedView()
            } label: {
                shortcutCard(
                    "Saved tracks",
                    subtitle: "View",
                    symbol: "bookmark",
                    tint: UfuqTheme.action
                )
            }
            .buttonStyle(.plain)
        }
    }
    private var horizon: some View {
        UfuqCard {
            NavigationLink { AchievementsView() } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    Label("Horizon Competencies", systemImage: "sparkles")
                        .font(.title3.weight(.semibold))
                    Text("No validated skills to show yet")
                        .font(.subheadline.weight(.medium)).foregroundStyle(UfuqTheme.action)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            NavigationLink { DiscoveryView() } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Explore your next opportunity")
                        .font(.subheadline.weight(.bold)).foregroundStyle(UfuqTheme.action)
                    Text("No Recommendations Yet").font(.headline)
                    Text("Browse opportunities").font(.subheadline).foregroundStyle(supportingText)
                    Image(systemName: "arrow.up.right").accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(UfuqTheme.contentSpacing)
                .background(UfuqTheme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    /// Shown until the student has a profile with details, skills & interests and a CV.
    private var showLaunchChecklist: Bool {
        guard profileChecked else { return false }
        guard let profile else { return true }
        let checklist = LaunchChecklist(profile: profile, cvReviewed: false)
        return !checklist.steps.prefix(3).allSatisfy(\.isReady)
    }
    
    private var launchChecklist: some View {
        UfuqCard {
            Label("Launch Checklist", systemImage: "checklist").font(.title3.weight(.semibold))
            Text("Review your profile before your next application.")
                .font(.subheadline).foregroundStyle(supportingText)
            NavigationLink { ProfileView() } label: {
                Text("Review my profile")
            }.buttonStyle(HomeActionButtonStyle(emphasis: .secondary))
        }
    }

    private func dashboardIcon(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol).font(.title3).foregroundStyle(tint)
            .frame(width: 36, height: 36)
            .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
            .accessibilityHidden(true)
    }

    private func shortcutCard(
        _ title: String,
        subtitle: String,
        symbol: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(
                    tint.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12)
                )
                .accessibilityHidden(true)

            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            Text(subtitle)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(supportingText)
                .multilineTextAlignment(.trailing)

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(supportingText)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 72)
        .background(
            UfuqTheme.surface,
            in: RoundedRectangle(cornerRadius: 22)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22))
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
            Text(message).font(.subheadline).foregroundStyle(supportingText)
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
            Text(message).font(.subheadline).foregroundStyle(supportingText)
            Button("Try again") { Task { await load() } }.buttonStyle(WorkspaceActionStyle())
        }
    }

    @MainActor private func load() async {
        let requestID = UUID()
        loadID = requestID
        loading = true
        project = nil
        activeProjectCount = 0
        timeline = JourneyTimeline(milestones: [])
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
                let records = try await service.journey(project: currentProject, uid: account.id, role: .student)
                guard isCurrentRequest() else { return }
                timeline = records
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

private struct HomeActionButtonStyle: ButtonStyle {
    enum Emphasis { case primary, secondary }
    let emphasis: Emphasis
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let primary = emphasis == .primary
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(primary ? UfuqTheme.onAction : UfuqTheme.action)
            .background(primary ? UfuqTheme.action : UfuqTheme.action.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
    }
}
