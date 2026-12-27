import SwiftUI
import UfuqModels

struct HomeView: View {
    @Binding var projectToOpenFromLaunch: String?
    var openProjectsFromWidget: Binding<Bool> = .constant(false)
    var widgetSubmissionRoute: Binding<WidgetRoute?> = .constant(nil)
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        Group {
            if let account = authentication.account, authentication.role == .student {
                StudentDashboard(account: account).id(account.id)
            }
        }
        .navigationDestination(isPresented: openProjectsFromWidget) {
            ProjectsView(initialSubmissionRoute: widgetSubmissionRoute.wrappedValue,
                         onConsumedSubmissionRoute: { widgetSubmissionRoute.wrappedValue = nil })
        }
        .navigationDestination(item: $projectToOpenFromLaunch) { projectID in
            ProjectsView(initialProjectID: projectID,
                         initialSubmissionRoute: widgetSubmissionRoute.wrappedValue,
                         onConsumedSubmissionRoute: { widgetSubmissionRoute.wrappedValue = nil })
        }
    }
}

private struct StudentDashboard: View {
    let account: UserAccount
    @State private var project: Project?
    @State private var timeline: JourneyTimeline?
    @State private var selectedStage: Milestone?
    @State private var projectFailed = false
    @State private var horizonSnapshot: HorizonProgressSnapshot?
    @State private var profile: StudentProfile?
    @State private var applications: [Application]?
    @State private var offerTitles: [String: String] = [:]
    @State private var savedCount: Int?
    @State private var meetings: (confirmed: Int, pending: Int)?
    @State private var loading = true
    @State private var requestID = UUID()

    private var incomplete: Bool {
        projectFailed || (project != nil && timeline == nil) || applications == nil ||
            savedCount == nil || meetings == nil
    }

    private var greeting: String {
        guard let first = account.displayName.split(whereSeparator: \.isWhitespace).first,
              !first.contains("@") else { return "Home" }
        return "Hi, \(first)"
    }

    var body: some View {
        WorkspacePage(title: greeting, presentation: .root) {
            if loading {
                UfuqLoadingView("Loading your dashboard…").frame(maxWidth: .infinity)
            } else {
                if let project {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        currentProject(project, at: context.date)
                    }
                }
                if incomplete {
                    HStack {
                        Text("Some dashboard information is unavailable.").font(.subheadline)
                        Spacer()
                        Button("Retry") { Task { await load() } }.foregroundStyle(UfuqTheme.action)
                    }
                }
                metrics
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let items = actions(at: context.date)
                    VStack(spacing: UfuqTheme.contentSpacing) {
                        UfuqActionQueueHeader {
                            WorkspacePage(title: "Action queue") {
                                StudentQueue(account: account, items: items, project: project, incomplete: incomplete, full: true)
                            }
                        }
                        StudentQueue(account: account, items: items, project: project, incomplete: incomplete)
                    }
                }
                if project == nil && !projectFailed { placementPrompt }
                if project != nil { followUp }
                opportunities
            }
        }
        .sheet(item: $selectedStage) { stage in
            if let project, let timeline {
                WorkspaceMilestonesPreview(project: project, milestones: [stage],
                                           timeline: timeline, isStudentStage: true)
            }
        }
        .toolbar(.visible, for: .tabBar)
        .task { await load() }
        .refreshable { await load() }
    }

    private var metrics: some View {
        UfuqDashboardKPIGrid(twoColumns: true) {
            NavigationLink { ApplicationsView() } label: {
                UfuqDashboardKPICard(title: "Applications", value: applications?.count.formatted() ?? "—")
            }
            NavigationLink { SavedView() } label: {
                UfuqDashboardKPICard(title: "Saved", value: savedCount?.formatted() ?? "—")
            }
            NavigationLink { journey } label: {
                UfuqDashboardKPICard(title: "Approved", value: approvedValue)
            }
            NavigationLink { MeetingsView() } label: {
                UfuqDashboardKPICard(title: "Meetings", value: meetings?.confirmed.formatted() ?? "—")
            }
        }
        .buttonStyle(.plain)
    }

    private var approvedValue: String {
        guard let timeline, timeline.applicableCount > 0 else { return "—" }
        return "\(timeline.approvedCount)/\(timeline.applicableCount)"
    }

    @ViewBuilder private var journey: some View {
        if let project {
            PlacementOnboardingView.PlacementJourneyEntryView(project: project)
        } else {
            ProjectsView()
        }
    }

    private func currentProject(_ project: Project, at now: Date) -> some View {
        UfuqGlassCard {
            SupervisionStatusBadge(text: "Active", color: .green)
            Text(project.title).font(.title3.bold())
            if let timeline {
                JourneyPlanetarySummary(timeline: timeline, onSelect: { selectedStage = $0 })
                if let current = timeline.current {
                    Text(timeline.title(for: current.stage) ?? current.stage.workspaceTitle)
                        .font(.subheadline.weight(.semibold))
                    let overdue = timeline.studentAction(at: now) == .overdue
                    HStack {
                        Text(current.status.workspaceTitle)
                        Spacer()
                        if let due = timeline.nodes.first(where: { $0.milestone?.id == current.id })?.dueDate,
                           current.status != .pendingReview {
                            Text("\(overdue ? "Overdue" : "Due") · \(due.formatted(.dateTime.day().month(.abbreviated)))")
                                .foregroundStyle(overdue ? UfuqTheme.destructive : .secondary)
                        }
                    }.font(.footnote)
                } else {
                    Text(timeline.hasUnassignedStages || timeline.nodes.isEmpty ? "Awaiting milestone assignment" :
                         timeline.applicableCount == 0 ? "No applicable stages" : "All applicable milestones approved")
                        .font(.subheadline)
                }
                if timeline.applicableCount > 0 {
                    HStack {
                        Text("\(timeline.approvedCount) of \(timeline.applicableCount) approved")
                        Spacer()
                        Text("Tap a planet").foregroundStyle(UfuqTheme.action).accessibilityHidden(true)
                    }
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
            } else {
                Text("Milestone progress unavailable").font(.subheadline)
            }
            NavigationLink { journey } label: { Text("Open journey") }
                .buttonStyle(UfuqPrimaryButtonStyle())
        }
    }

    private var placementPrompt: some View {
        UfuqGlassCard {
            Text("Find your placement").font(.headline)
            NavigationLink { DiscoveryView() } label: { Text("Explore opportunities") }
                .buttonStyle(UfuqPrimaryButtonStyle())
        }
    }

    private var followUp: some View {
        UfuqManagementList(title: "FOLLOW-UP") {
            NavigationLink { MeetingsView() } label: {
                UfuqManagementRow(title: "Meetings", symbol: "calendar", color: UfuqTheme.action,
                                  count: meetings?.confirmed)
            }
            if let project {
                if let timeline {
                    UfuqManagementDivider()
                    NavigationLink {
                        ProjectFeedbackView(project: project, studentID: account.id,
                                            studentName: account.displayName, milestones: timeline.milestones)
                    } label: {
                        UfuqManagementRow(title: "Updates & feedback", symbol: "text.bubble", color: .indigo)
                    }
                }
                UfuqManagementDivider()
                NavigationLink { ProjectBlockersView(projectID: project.id) } label: {
                    UfuqManagementRow(title: "My blockers", symbol: "flag", color: UfuqTheme.destructive)
                }
            }
            if let profile, !profile.cohortID.isEmpty {
                UfuqManagementDivider()
                AcademicSupervisorRow(studentID: account.id, cohortID: profile.cohortID)
                    .padding(.vertical, UfuqTheme.contentSpacing)
            }
        }
    }

    private var opportunities: some View {
        UfuqManagementList(title: "OPPORTUNITIES & DEVELOPMENT") {
            if project == nil && !projectFailed {
                NavigationLink { ApplicationsView() } label: {
                    UfuqManagementRow(title: "My applications", symbol: "doc.text", color: .indigo)
                }
                UfuqManagementDivider()
                NavigationLink { SavedView() } label: {
                    UfuqManagementRow(title: "Saved opportunities", symbol: "bookmark", color: UfuqTheme.gold)
                }
                UfuqManagementDivider()
            }
            NavigationLink {
                AchievementsView(initialProfile: profile, initialSnapshot: horizonSnapshot)
            } label: {
                UfuqManagementRow(title: "Horizon competencies", symbol: "sparkles", color: .mint,
                                  subtitle: horizonSnapshot?.homeSummaryText)
            }
            UfuqManagementDivider()
            ProjectWorkspacesLink()
        }
    }

    private func actions(at now: Date) -> [StudentTask] {
        var items: [StudentTask] = []
        if let timeline, let action = timeline.studentAction(at: now), let current = timeline.current {
            let name = timeline.title(for: current.stage) ?? current.stage.workspaceTitle
            switch action {
            case .revise: items.append(.revision(name))
            case .overdue: items.append(.overdue(name))
            case .dueSoon: items.append(.due(name))
            }
        }
        if let applications {
            let offers = applications.filter { ApplicantFilter.openOffers.includes($0, at: now) }
            for application in offers.sorted(by: {
                ($0.offer?.responseDeadline ?? .distantFuture) < ($1.offer?.responseDeadline ?? .distantFuture)
            }) {
                let title = offerTitles[application.opportunityID] ?? "Placement offer"
                items.append(.offer(application.id, title))
            }
            let ready = profile.map {
                LaunchChecklist(profile: $0, cvReviewed: false).steps.prefix(3).allSatisfy(\.isReady)
            } ?? false
            if !ready { items.append(.profile) }
        }
        if let meetings, meetings.pending > 0 { items.append(.meetings(meetings.pending)) }
        return items
    }

    @MainActor private func load() async {
        let id = UUID()
        requestID = id
        loading = true
        guard FirebaseBootstrap.status == .ready else {
            projectFailed = true
            loading = false
            return
        }
        let catalogue = LiveApplications(account: account)
        let saved = SavedOpportunitiesStore(userID: account.id)
        async let catalogueLoad: Void = catalogue.loadDashboardRecords()
        async let savedLoad: Void = saved.load()
        let service = FirebaseProjectService()
        let projects = try? await service.projects(uid: account.id, role: .student)
        async let counts = try? FirebaseMeetingService().dashboardCounts(
            uid: account.id, role: .student, projects: projects ?? [])
        let active = projects?.first { $0.status == .active }
        var progress: JourneyTimeline?
        if let active {
            progress = try? await service.journey(project: active, uid: account.id, role: .student)
        }
        let (_, _, totals) = await (catalogueLoad, savedLoad, counts)
        guard !Task.isCancelled, requestID == id else { return }
        projectFailed = projects == nil
        project = active
        timeline = progress
        profile = catalogue.profile
        applications = catalogue.error == nil ? catalogue.applications : nil
        if saved.errorMessage == nil, catalogue.error == nil {
            let ids = saved.savedIDs
            savedCount = catalogue.opportunities.filter { ids.contains($0.id) }.count
        } else {
            savedCount = nil
        }
        offerTitles = Dictionary(catalogue.opportunities.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        meetings = projects == nil ? nil : totals
        loading = false
        horizonSnapshot = nil
        guard let projects else { return }
        if let active, let progress {
            ProgressWidgetBridge.syncStudentProject(active, timeline: progress)
        } else if active == nil {
            ProgressWidgetBridge.syncNoActiveProject()
        }

        // Historical evidence still counts after the placement ends.
        let horizon = try? await FirebaseHorizonService().load(
            uid: account.id, preloadedProjects: projects, preloadedProfile: profile)
        guard !Task.isCancelled, requestID == id else { return }
        horizonSnapshot = horizon
    }
}

private enum StudentTask: Hashable {
    case revision(String), overdue(String), due(String), offer(String, String), meetings(Int), profile

    var group: StudentQueue.Filter {
        switch self {
        case .revision, .overdue, .due: .journey
        case .offer, .meetings, .profile: .followUp
        }
    }

    var row: UfuqManagementRow {
        switch self {
        case .revision(let name):
            UfuqManagementRow(title: "Revise submission", symbol: "pencil", color: .orange, subtitle: name)
        case .overdue(let name):
            UfuqManagementRow(title: "Overdue milestone", symbol: "clock", color: UfuqTheme.destructive, subtitle: name)
        case .due(let name):
            UfuqManagementRow(title: "Milestone due soon", symbol: "calendar", color: UfuqTheme.gold, subtitle: name)
        case .offer(_, let title):
            UfuqManagementRow(title: "Respond to offer", symbol: "envelope.open", color: .green, subtitle: title)
        case .meetings(let count):
            UfuqManagementRow(title: "Respond to meetings", symbol: "calendar", color: .indigo, count: count)
        case .profile:
            UfuqManagementRow(title: "Complete your profile", symbol: "person", color: UfuqTheme.action)
        }
    }
}

private struct StudentQueue: View {
    enum Filter: String, CaseIterable {
        case all = "All", journey = "Journey", followUp = "Follow-up"
        var symbol: String {
            switch self {
            case .all: "tray"
            case .journey: "flag"
            case .followUp: "clock.arrow.circlepath"
            }
        }
    }

    let account: UserAccount
    let items: [StudentTask]
    let project: Project?
    let incomplete: Bool
    var full = false
    @State private var filter = Filter.all

    private func matches(_ value: Filter) -> [StudentTask] {
        items.filter { value == .all || $0.group == value }
    }

    var body: some View {
        let results = matches(filter)
        UfuqFilterBar(label: "Student actions", selection: $filter, options: Filter.allCases,
                      title: { "\($0.rawValue) \(matches($0).count)" }, symbol: { $0.symbol })
        if results.isEmpty {
            if incomplete {
                Text("Some actions couldn’t be checked. Refresh Home to try again.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            } else {
                UfuqEmptyActionQueue(message: items.isEmpty ? "You’re up to date." : "Nothing needs attention in this filter.")
            }
        } else {
            VStack(spacing: 0) {
                ForEach(results.prefix(full ? results.count : 3), id: \.self) { item in
                    if item != results.first { UfuqManagementDivider() }
                    NavigationLink {
                        switch item {
                        case .meetings: MeetingsView()
                        case .offer(let id, _):
                            StudentApplicationStatusDestination(account: account, applicationID: id)
                        case .profile: ProfileView()
                        case .revision, .overdue, .due:
                            if let project {
                                PlacementOnboardingView.PlacementJourneyEntryView(project: project)
                            }
                        }
                    } label: { item.row }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .ufuqGlass()
        }
    }
}
