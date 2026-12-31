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
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var previousApproved = 0
    @State private var newApproval: String?
    @State private var celebrating = false
    @State private var selectedStage: Milestone?
    @State private var showingJourney = false
    @State private var project: Project?
    @State private var timeline: JourneyTimeline?
    @State private var projectFailed = false
    @State private var horizonFailed = false
    @State private var horizonSnapshot: HorizonProgressSnapshot?
    @State private var profile: StudentProfile?
    @State private var applications: [Application]?
    @State private var offerTitles: [String: String] = [:]
    @State private var meetings: MeetingDashboardCounts?
    @State private var loading = true
    @State private var requestID = UUID()

    private var incomplete: Bool {
        projectFailed || (project != nil && timeline == nil) || applications == nil ||
            meetings == nil
    }

    var body: some View {
        DashboardPage(inset: WorkspaceStyle.inset, loading: loading, header: { greeting in
            studentGreeting(greeting)
        }) {
            if let project {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    currentProject(project, at: context.date)
                }
            }
            if incomplete || horizonFailed {
                UfuqFeedback(kind: .warning, message: incomplete
                    ? "Some dashboard information is unavailable."
                    : "Couldn’t load your Horizon progress.") {
                    Task { await load() }
                }
            }
            if let profile, !profile.cohortID.isEmpty {
                AcademicSupervisorRow(studentID: account.id, cohortID: profile.cohortID)
                    .id(profile.cohortID)
            }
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
        .task(id: newApproval) {
            guard newApproval != nil else { return }
            celebrating = true
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled {
                previousApproved = timeline?.approvedCount ?? 0
                celebrating = false
            }
        }
        .sheet(item: $selectedStage) { stage in
            if let project, let timeline {
                WorkspaceMilestonesPreview(project: project, milestones: [stage],
                                           timeline: timeline, isStudentStage: true)
            }
        }
        .navigationDestination(isPresented: $showingJourney) { journey }
        .toolbar(.visible, for: .tabBar)
        .task { await load() }
        .refreshable { await load() }
    }

    private func studentGreeting(_ greeting: String) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let items = loading ? [] : actions(at: context.date)
            let priority = greetingTask(in: items)
            let label = CrewGreeting(role: .student, greeting: greeting, count: loading ? nil : items.count,
                                     prompt: priority?.prompt, incomplete: !loading && incomplete,
                                     concerned: items.contains { if case .overdue = $0 { true } else { false } },
                                     celebrating: celebrating)
            if let priority {
                NavigationLink { priority.destination(account: account, project: project) } label: { label }
                    .buttonStyle(.plain)
            } else {
                label
            }
        }
    }

    // Only the greeting compares offer deadlines with coursework. Queue order stays independent.
    private func greetingTask(in items: [StudentTask]) -> StudentTask? {
        guard let first = items.first else { return nil }
        switch first {
        case .due:
            // Offers are already ordered by their response deadline.
            guard let offer = items.dropFirst().first, case .offer(let id, _) = offer,
                  let expiry = applications?.first(where: { $0.id == id })?.offer?.responseDeadline,
                  let timeline, let current = timeline.current,
                  let due = timeline.nodes.first(where: { $0.milestone?.id == current.id })?.dueDate
            else { return first }
            return expiry < due ? offer : first
        case .profile:
            // A meeting reply takes precedence over completing a profile.
            return items.last
        case .overdue, .revision, .offer, .meetings:
            return first
        }
    }

    @ViewBuilder private var journey: some View {
        if let project {
            PlacementOnboardingView.PlacementJourneyEntryView(project: project)
        } else {
            ProjectsView()
        }
    }

    private func currentProject(_ project: Project, at now: Date) -> some View {
        UfuqGlassCard(surfaceOpacity: 0.7) {
            if project.status == .completed {
                Label("Journey complete", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                Text(project.title).font(.title3.bold())
                if let completedAt = project.completedAt {
                    Text("Completed \(completedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.subheadline).foregroundStyle(UfuqTheme.glassCaption)
                }
            } else if let timeline, let current = timeline.current {
                VStack(alignment: .leading, spacing: 4) {
                    Text(timeline.title(for: current.stage) ?? current.stage.workspaceTitle)
                        .font(.title3.bold())
                    Text(project.title).font(.subheadline).foregroundStyle(UfuqTheme.glassCaption)
                }
                if let decision = timeline.pendingPartnerDecision {
                    Text(decision == .proposalApproval ? "Awaiting partner approval" : "Awaiting partner sign-off")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                } else if current.status == .pendingReview || current.status == .changesRequested {
                    Text(current.status.workspaceTitle).font(.subheadline.weight(.semibold))
                }
                if timeline.currentNeedsStudentSubmission,
                   let due = timeline.nodes.first(where: { $0.milestone?.id == current.id })?.dueDate {
                    deadline(due, at: now)
                }
            } else {
                Text(project.title).font(.title3.bold())
                if let timeline {
                    Text(timeline.hasUnassignedStages || timeline.nodes.isEmpty ? "Awaiting milestone assignment" :
                         timeline.applicableCount == 0 ? "No applicable stages" : "All applicable milestones approved")
                        .font(.subheadline)
                } else {
                    Text("Milestone progress unavailable").font(.subheadline)
                }
            }
            if let timeline, timeline.applicableCount > 0 {
                JourneyPlanetarySummary(timeline: timeline, onSelect: { selectedStage = $0 },
                                        approvedID: newApproval)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius, style: .continuous))
        .onTapGesture { showingJourney = true }
        .accessibilityAction(named: Text("Open journey")) { showingJourney = true }
    }

    private func deadline(_ due: Date, at now: Date) -> some View {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: due)).day ?? 0
        let relative = switch days {
        case ..<(-1): "\(-days) days overdue"
        case -1: "1 day overdue"
        case 0: "today"
        case 1: "tomorrow"
        default: "in \(days) days"
        }
        let urgent = days <= 3
        return Text("Due \(due.formatted(.dateTime.day().month(.abbreviated))) · \(relative)")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(days < 0 ? UfuqTheme.destructive : urgent ? UfuqTheme.gold : UfuqTheme.glassCaption)
            .padding(.horizontal, urgent ? 10 : 0)
            .padding(.vertical, urgent ? 5 : 0)
            .background(urgent ? UfuqTheme.surface : Color.clear, in: RoundedRectangle(cornerRadius: 10))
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
                                  count: meetings?.awaitingResponse)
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

        }
    }

    private var opportunities: some View {
        UfuqManagementList(title: "OPPORTUNITIES & DEVELOPMENT") {
            if project?.status != .active && !projectFailed {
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
        if let meetings, meetings.responseNeeded > 0 { items.append(.meetings(meetings.responseNeeded)) }
        return items
    }

    @MainActor private func load() async {
        let id = UUID()
        requestID = id
        // Keep the existing dashboard and scroll position during background refreshes.
        guard FirebaseBootstrap.status == .ready else {
            projectFailed = true
            loading = false
            return
        }
        let catalogue = LiveApplications(account: account)
        async let catalogueLoad: Void = catalogue.loadDashboardRecords()
        let service = FirebaseProjectService()
        let projects = try? await service.projects(uid: account.id, role: .student)
        async let counts = try? FirebaseMeetingService().dashboardCounts(
            uid: account.id, role: .student, projects: projects ?? [])
        let active = projects?.first { $0.status == .active }
        let latestCompleted = projects?.filter { $0.status == .completed }.max {
            let left = $0.completedAt ?? $0.createdAt
            let right = $1.completedAt ?? $1.createdAt
            return left == right ? $0.id < $1.id : left < right
        }
        let featured = active ?? latestCompleted
        var progress: JourneyTimeline?
        if let featured {
            progress = try? await service.journey(project: featured, uid: account.id, role: .student)
        }
        let (_, totals) = await (catalogueLoad, counts)
        guard !Task.isCancelled, requestID == id else { return }
        projectFailed = projects == nil
        project = featured
        timeline = progress
        celebrating = false
        newApproval = nil
        if let active, let progress, !progress.templateUnavailable, !progress.milestones.isEmpty {
            let key = "ufuq.approvals.\(account.id).\(active.id)"
            let approved = progress.milestones.filter { $0.status == .approved }.map(\.id)
            // First load establishes a baseline, so old approvals never trigger a flight.
            let previous = UserDefaults.standard.stringArray(forKey: key) ?? approved
            newApproval = approved.last { !previous.contains($0) }
            previousApproved = newApproval == nil ? approved.count : min(previous.count, approved.count)
            UserDefaults.standard.set(approved, forKey: key)
        } else {
            previousApproved = progress?.approvedCount ?? 0
        }
        profile = catalogue.profile
        applications = catalogue.error == nil ? catalogue.applications : nil
        offerTitles = Dictionary(catalogue.opportunities.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        meetings = projects == nil ? nil : totals
        loading = false
        horizonFailed = false
        guard let projects else {
            horizonSnapshot = nil
            return
        }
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
        horizonFailed = horizon == nil
    }
}

private enum StudentTask: Hashable {
    case revision(String), overdue(String), due(String), offer(String, String), meetings(Int), profile

    var prompt: String {
        switch self {
        case .revision(let name): "Your supervisor asked you to revise \(name)."
        case .overdue(let name): "\(name) is overdue. Let’s get it submitted."
        case .due(let name): "\(name) is due soon. Ready to submit?"
        case .offer(_, let title): title == "Placement offer" ? "Your placement offer needs a reply." : "You have an offer for \(title). Ready to reply?"
        case .meetings: "A meeting invitation needs your reply."
        case .profile: "Let’s finish setting up your profile."
        }
    }

    @MainActor @ViewBuilder
    func destination(account: UserAccount, project: Project?) -> some View {
        switch self {
        case .meetings: MeetingsView()
        case .offer(let id, _):
            StudentApplicationStatusDestination(account: account, applicationID: id)
        case .profile: ProfileView()
        case .revision, .overdue, .due:
            if let project {
                PlacementOnboardingView.PlacementJourneyEntryView(project: project)
            }
        }
    }

    var group: StudentQueue.Filter {
        switch self {
        case .revision, .overdue, .due: .journey
        case .offer, .meetings, .profile: .followUp
        }
    }

    var row: UfuqActionQueueCard {
        switch self {
        case .revision(let name):
            UfuqActionQueueCard(symbol: "pencil", tint: UfuqTheme.destructive, status: "Revise submission", title: name)
        case .overdue(let name):
            UfuqActionQueueCard(symbol: "clock", tint: UfuqTheme.destructive, status: "Overdue milestone", title: name, urgent: true)
        case .due(let name):
            UfuqActionQueueCard(symbol: "calendar", tint: UfuqTheme.gold, status: "Milestone due soon", title: name)
        case .offer(_, let title):
            UfuqActionQueueCard(symbol: "envelope.open", tint: UfuqTheme.action, status: "Respond to offer", title: title)
        case .meetings(let count):
            UfuqActionQueueCard(symbol: "calendar", tint: UfuqTheme.action, status: "Respond to meetings", title: "\(count) awaiting response")
        case .profile:
            UfuqActionQueueCard(symbol: "person", tint: UfuqTheme.action, status: "Complete your profile", title: "Review your profile")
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
                UfuqEmptyActionQueue(isFiltered: filter != .all)
            }
        } else {
            VStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(results.prefix(full ? results.count : 3), id: \.self) { item in
                    NavigationLink {
                        item.destination(account: account, project: project)
                    } label: {
                        item.row
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }
}
