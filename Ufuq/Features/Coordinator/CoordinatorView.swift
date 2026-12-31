//
//  CoordinatorView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 11/12/2026.
//

import SwiftUI
import UfuqModels

struct CoordinatorView: View {
    enum PreviewMode {
        case none
        case populated
        case emptyQueue
    }

    private enum ActionFilter: String, CaseIterable {
        case all = "All"
        case unassigned = "Access"
        case blockers = "Blockers"
        case registrations = "Registrations"
    }

    private let previewMode: PreviewMode

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme

    @State private var snapshot: CoordinatorOverviewSnapshot?
    @State private var studentCount: Int?
    @State private var projectCount: Int?
    @State private var supervisorCount: Int?
    @State private var partnerCount: Int?
    @State private var overviewRequestID = UUID()
    @State private var isLoading = true
    @State private var isLoadingCounts = true
    @State private var errorMessage: String?
    @State private var countsError: String?
    @State private var countRequestID = UUID()
    @State private var countAccountID: String?
    @State private var managementRefreshID = 0
    @State private var blockerStore = CoordinatorBlockerStore()
    @State private var registrations: [IndustryPartnerRegistration] = []
    @State private var registrationOwner: String?
    @State private var registrationFailed = false
    @State private var registrationRequest = UUID()
    @State private var selectedFilter: ActionFilter = .all
    @State private var selectedBlocker: BlockerQueueItem?
    @State private var fullQueueBlocker: BlockerQueueItem?
    @State private var fullQueueAssignment: CoordinatorUnassignedProjectItem?

    @State private var assigningSupervisor: CoordinatorUnassignedProjectItem?
    @State private var selectedStudentItem: CoordinatorOverdueCheckpointItem?

    init(previewMode: PreviewMode = .none) {
        self.previewMode = previewMode
    }

    // MARK: - Derived State

    private var isPreview: Bool {
        previewMode != .none
    }

    private var actionItems: [CoordinatorUnassignedProjectItem] {
        (snapshot?.actionItems ?? []).compactMap {
            if case .unassignedProject(let project) = $0 { return project }
            return nil
        }
    }

    private var alertBadgeColor: Color {
        SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme)
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isPreview)-\(CoordinatorRefreshCenter.shared.revision)"
    }

    @ViewBuilder private func coordinatorGreeting(_ greeting: String) -> some View {
        let blocker = blockerStore.openItems.first
        let assignment = actionItems.min { $0.createdAt < $1.createdAt }
        let registration = pendingRegistrations.first
        let prompt = blocker.map { "\($0.studentName) needs your help with an escalated blocker." }
            ?? assignment.map { "Let’s set up supervisor access for \($0.projectTitle)." }
            ?? registration.map { "Review \($0.contactName)’s partner registration." }
        let label = CrewGreeting(role: .control, greeting: greeting, count: totalActions, prompt: prompt,
                                 incomplete: errorMessage != nil || registrationFailed || blockerStore.failed || snapshot?.warnings.isEmpty == false)
        if let blocker {
            Button { selectedBlocker = blocker } label: { label }.buttonStyle(.plain)
        } else if let assignment {
            Button { assigningSupervisor = assignment } label: { label }.buttonStyle(.plain)
        } else if let registration {
            NavigationLink { PartnerRegistrationReviewView(request: registration) } label: { label }
                .buttonStyle(.plain)
        } else {
            label
        }
    }

    // MARK: - Body

    var body: some View {
        DashboardPage(loading: isLoading && snapshot == nil, header: { greeting in
            coordinatorGreeting(greeting)
        }) {
            statisticsSection

            if let countsError {
                HStack {
                    Label(countsError, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                    Spacer()
                    Button("Retry") { Task { await loadCounts() } }
                        .frame(minHeight: 44)
                }
            }

            if let snapshot, !snapshot.warnings.isEmpty {
                warningsBanner(snapshot.warnings)
            }

            actionQueueSection

            CoordinatorManagementSection(isPreview: isPreview, refreshID: managementRefreshID,
                                         blockerStore: blockerStore, registrationCount: registrationCount)

            if let snapshot, !snapshot.isLoadingDetails {
                StudentStageChart(stages: snapshot.stageDistribution)
                    .padding(.bottom, UfuqTheme.spacing)
            }
        }
        .task(id: sessionTaskKey) {
            await load()
        }
        .task(id: sessionTaskKey) {
            await loadCounts()
        }
        .task(id: sessionTaskKey) {
            await loadBlockers()
        }
        .task(id: sessionTaskKey) { await loadRegistrations() }
        .refreshable {
            await loadRegistrations()
            managementRefreshID += 1
            await loadCounts()
            await load()
            await loadBlockers()
        }
        .sheet(item: $assigningSupervisor) { item in
            CoordinatorAssignSupervisorView(
                item: item,
                observedSupervisors: snapshot?.observedSupervisors ?? []
            )
        }
        .navigationDestination(item: $selectedStudentItem) { item in
            StudentDirectoryDestination(studentID: item.student.id, cohortID: item.cohortID)
        }
        .sheet(item: $selectedBlocker, onDismiss: { Task { await loadBlockers() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }

    // MARK: - Statistics Cards

    private var statisticsSection: some View {
        UfuqDashboardKPIGrid {
            NavigationLink {
                AcademicDirectoryView(role: .student, initialStatus: .active)
            } label: {
                UfuqDashboardKPICard(title: "Students", symbol: "person.2",
                                     value: countValue(studentCount), color: UfuqTheme.ink)
            }
            NavigationLink {
                ProjectsView(activeOnly: true)
            } label: {
                UfuqDashboardKPICard(title: "Projects", symbol: "folder",
                                     value: countValue(projectCount), color: UfuqTheme.action)
            }
            NavigationLink {
                AcademicDirectoryView(role: .supervisor, initialStatus: .active)
            } label: {
                UfuqDashboardKPICard(title: "Supervisors", symbol: "person.badge.shield.checkmark",
                                     value: countValue(supervisorCount),
                                     color: colorScheme == .dark ? UfuqTheme.gold : UfuqTheme.ink)
            }
            NavigationLink {
                PartnerDirectoryView(initialStatus: .active)
            } label: {
                UfuqDashboardKPICard(title: "Partners", symbol: "building.2",
                                     value: countValue(partnerCount), color: UfuqTheme.action)
                    .accessibilityHint("Shows active partner accounts")
            }
        }
        .buttonStyle(.plain)
    }

    private func countValue(_ count: Int?) -> String {
        count.map(String.init) ?? (isLoadingCounts ? "…" : "—")
    }

    // MARK: - Next Checkpoint Card

    private var checkpointCard: some View {
        UfuqCard {
            HStack {
                Text("ACTIVE COHORT")
                    .font(.caption.weight(.bold))
                    .tracking(0.6)
                    .foregroundStyle(UfuqTheme.secondaryText)
                Spacer()
                Label("Active", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.success)
            }

            Text(snapshot?.cohortSubtitle ?? "Cohort overview")
                .font(.title2.bold())
                .foregroundStyle(UfuqTheme.ink)

            HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
                Image(systemName: "calendar")
                    .font(.title2)
                    .foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    if (isLoading && snapshot == nil) || (snapshot?.isLoadingDetails == true) {
                        Text("Next checkpoint")
                            .font(.subheadline.weight(.semibold))
                        Text("Checking cohort deadlines and supervisor assignments…")
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.secondaryText)
                    } else if let errorMessage, snapshot == nil {
                        Text("Checkpoints unavailable")
                            .font(.subheadline.weight(.semibold))
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.secondaryText)
                    } else if let snapshot {
                        if let nextDate = snapshot.nextCheckpointDate {
                            Text("Next checkpoint · \(nextDate.formatted(.dateTime.day().month(.abbreviated)))")
                                .font(.subheadline.weight(.semibold))
                        } else {
                            Text("Next checkpoint · None scheduled")
                                .font(.subheadline.weight(.semibold))
                        }

                        Text(checkpointSummary(for: snapshot))
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.secondaryText)
                    } else {
                        Text("Next checkpoint")
                            .font(.subheadline.weight(.semibold))
                        Text("Sign in as an authorized coordinator to load cohort checkpoints.")
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.secondaryText)
                    }
                }

                Spacer(minLength: 0)
            }
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.14, green: 0.11, blue: 0.40), Color(red: 0.08, green: 0.10, blue: 0.25)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ), in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    private func checkpointSummary(for snapshot: CoordinatorOverviewSnapshot) -> String {
        let unassignedLabel = snapshot.unassignedStudentsCount == 1
            ? "1 student awaiting supervisor access"
            : "\(snapshot.unassignedStudentsCount) students awaiting supervisor access"
        if snapshot.unplacedStudentsCount > 0 {
            return "\(unassignedLabel) · \(snapshot.unplacedStudentsCount) awaiting project"
        }
        return unassignedLabel
    }

    // MARK: - Warnings Banner

    private func warningsBanner(_ warnings: [String]) -> some View {
        UfuqCard {
            Label("Some cohort records could not be verified", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))

            ForEach(warnings, id: \.self) { warning in
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }

    // MARK: - Action Queue

    private var pendingRegistrations: [IndustryPartnerRegistration] {
        guard !isPreview, authentication.role == .coordinator, let uid = authentication.account?.id,
              registrationOwner == uid else { return [] }
        return registrations
    }

    private var registrationCount: Int? {
        if isPreview { return 0 }
        guard !registrationFailed, registrationOwner != nil, registrationOwner == authentication.account?.id else { return nil }
        return pendingRegistrations.count
    }

    @MainActor private func loadRegistrations() async {
        guard !isPreview, let uid = authentication.account?.id, authentication.role == .coordinator else { return }
        let request = UUID()
        registrationRequest = request
        registrationFailed = false
        do {
            let result = try await FirebasePartnerRegistrationService().pendingRequests()
            guard registrationRequest == request, authentication.account?.id == uid,
                  authentication.role == .coordinator else { return }
            registrations = result
            registrationOwner = uid
        } catch {
            guard !Task.isCancelled, registrationRequest == request, authentication.account?.id == uid,
                  authentication.role == .coordinator else { return }
            registrations = []
            registrationOwner = nil
            registrationFailed = true
        }
    }

    private var totalActions: Int? {
        guard let registrationCount else { return nil }
        guard let snapshot, !snapshot.isLoadingDetails, snapshot.warnings.isEmpty,
              isPreview || (blockerStore.hasLoaded && !blockerStore.failed) else { return nil }
        return actionItems.count + blockerStore.openItems.count + registrationCount
    }

    private var fullQueue: some View {
        ScrollView {
            actionQueueContent(full: true)
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
        }
        .background { WorkspaceBackground().ignoresSafeArea() }
        .workspaceScreenTitle("Action queue", presentation: .pushed)
        .task(id: sessionTaskKey) { await loadRegistrations() }
        .refreshable {
            await loadRegistrations()
            await load()
            await loadBlockers()
        }
        .sheet(item: $fullQueueAssignment) { item in
            CoordinatorAssignSupervisorView(
                item: item, observedSupervisors: snapshot?.observedSupervisors ?? []
            )
        }
        .sheet(item: $fullQueueBlocker, onDismiss: { Task { await loadBlockers() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }

    private var actionQueueSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqActionQueueHeader { fullQueue }
            actionQueueContent(full: false)
        }
    }

    private func actionQueueContent(full: Bool) -> some View {
        let showAssignments = selectedFilter == .all || selectedFilter == .unassigned
        let showBlockers = selectedFilter == .all || selectedFilter == .blockers
        let showRegistrations = selectedFilter == .all || selectedFilter == .registrations
        let requests = showRegistrations ? pendingRegistrations : []
        let registrationsLoading = showRegistrations && registrationCount == nil && !registrationFailed
        let registrationsFailed = showRegistrations && registrationFailed
        let allProjects = showAssignments ? actionItems : []
        let allBlockers = showBlockers ? blockerStore.openItems : []
        // Reserve one of Home’s three slots for each nonempty category.
        let remaining = requests.isEmpty ? 3 : 2
        let blockerLimit = allProjects.isEmpty ? remaining : remaining - 1
        let blockers = full ? allBlockers : Array(allBlockers.prefix(blockerLimit))
        let projects = full ? allProjects : Array(allProjects.prefix(remaining - blockers.count))
        let visibleRequests = full ? requests : Array(requests.prefix(max(0, 3 - blockers.count - projects.count)))
        let assignmentsLoading = showAssignments && ((isLoading && snapshot == nil)
            || (snapshot?.isLoadingDetails == true && actionItems.isEmpty))
        let blockersLoading = showBlockers && !isPreview && (blockerStore.loading
            || (!blockerStore.hasLoaded && !blockerStore.failed))
        let assignmentsFailed = showAssignments && errorMessage != nil && snapshot == nil
        let blockersFailed = showBlockers && blockerStore.failed

        return VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqFilterBar(
                label: "Action queue filter", selection: $selectedFilter, options: ActionFilter.allCases,
                title: actionFilterLabel, symbol: { filter in
                    switch filter {
                    case .all: "tray"
                    case .unassigned: "person.crop.circle.badge.questionmark"
                    case .blockers: "flag"
                    case .registrations: "building.2"
                    }
                }
            )

            if registrationsFailed {
                HStack {
                    Label("Unable to load registrations", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                    Spacer()
                    Button("Retry") { Task { await loadRegistrations() } }.frame(minHeight: 44)
                }
            }
            if assignmentsLoading || blockersLoading || registrationsLoading {
                UfuqLoadingView("Loading actions…").font(.subheadline)
            }
            if assignmentsFailed {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Label("Unable to load assignments", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    if let errorMessage { Text(errorMessage).font(.caption).foregroundStyle(UfuqTheme.secondaryText) }
                    Button("Try again") {
                        Task { await load() }
                    }
                    .frame(minHeight: 44)
                }
            }
            if blockersFailed {
                HStack {
                    Label("Unable to load escalated blockers", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                    Spacer()
                    Button("Retry") { Task { await loadBlockers() } }.frame(minHeight: 44)
                }
            }
            if showBlockers && blockerStore.namesUnavailable {
                Label("Some student names are unavailable.", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
            if !blockers.isEmpty || !projects.isEmpty || !visibleRequests.isEmpty {
                ForEach(blockers, id: \.id) { item in
                    blockerAction(item, full: full)
                }
                ForEach(projects, id: \.id) { item in
                    unassignedProjectCard(item, full: full)
                }
                ForEach(visibleRequests) { request in
                    NavigationLink {
                        PartnerRegistrationReviewView(request: request)
                    } label: {
                        UfuqActionQueueCard(symbol: "building.2", tint: UfuqTheme.action,
                            status: "Partner registration",
                            title: request.contactName, subtitle: request.organizationName)
                    }
                    .buttonStyle(.plain)
                }
            } else if !assignmentsLoading && !blockersLoading && !registrationsLoading
                        && !assignmentsFailed && !blockersFailed && !registrationsFailed {
                UfuqEmptyActionQueue(isFiltered: selectedFilter != .all)
            }
        }
    }

    private func actionFilterLabel(_ filter: ActionFilter) -> String {
        let assignmentsReady = snapshot != nil && snapshot?.isLoadingDetails == false
        let blockersReady = isPreview || blockerStore.hasLoaded
        switch filter {
        case .all:
            guard assignmentsReady && blockersReady, let registrationCount else { return filter.rawValue }
            return "\(filter.rawValue) \(actionItems.count + blockerStore.openItems.count + registrationCount)"
        case .unassigned:
            guard assignmentsReady else { return filter.rawValue }
            return "\(filter.rawValue) \(actionItems.count)"
        case .registrations:
            guard let registrationCount else { return filter.rawValue }
            return "\(filter.rawValue) \(registrationCount)"
        case .blockers:
            guard blockersReady else { return filter.rawValue }
            return "\(filter.rawValue) \(blockerStore.openItems.count)"
        }
    }

    // MARK: - Unassigned Project Card

    private func unassignedProjectCard(_ item: CoordinatorUnassignedProjectItem, full: Bool) -> some View {
        let assignmentColor = SupervisionToneStyle.color(for: .review, colorScheme: colorScheme)
        let studentNames = item.students.isEmpty ? "No students assigned" : item.students.map(\.label).joined(separator: ", ")
        return Button {
            if full { fullQueueAssignment = item } else { assigningSupervisor = item }
        } label: {
            UfuqActionQueueCard(symbol: "person.badge.plus", tint: assignmentColor,
                                status: "Supervisor access pending", title: studentNames)
        }
        .buttonStyle(.plain)
    }

    private func blockerAction(_ item: BlockerQueueItem, full: Bool) -> some View {
        BlockerActionRow(item: item, presentation: .dashboard) {
            if full { fullQueueBlocker = item } else { selectedBlocker = item }
        }
    }

    // MARK: - Overdue Checkpoint Card

    private func overdueCheckpointCard(_ item: CoordinatorOverdueCheckpointItem) -> some View {
        UfuqCard {
            cardHeaderRow(
                leadingText: "\(item.student.label) · \(item.projectTitle)",
                badgeText: item.statusBadgeText,
                badgeColor: alertBadgeColor
            )

            Text("Checkpoint overdue")
                .font(.title3.bold())

            Text(item.supportingDescription)
                .font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)

            Divider()

            ReviewActionPair {
                Button {
                    selectedStudentItem = item
                } label: {
                    Text("View student")
                }
                .buttonStyle(ReviewActionStyle(isPrimary: false))
                .accessibilityLabel("View student details for \(item.student.label)")

                NavigationLink {
                    CoordinatorCheckpointProgressView(
                        item: item,
                        isDemo: isPreview
                    )
                } label: {
                    Text("Review progress")
                }
                .buttonStyle(ReviewActionStyle(isPrimary: true))
                .accessibilityLabel("Review checkpoint progress for \(item.student.label)")
            }
        }
    }

    private func cardHeaderRow(
        leadingText: String,
        badgeText: String,
        badgeColor: Color
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                Text(leadingText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(colorScheme == .dark ? UfuqTheme.ink : .secondary)

                Spacer(minLength: UfuqTheme.compactSpacing)

                Text(badgeText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(badgeColor)
            }

            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text(leadingText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(colorScheme == .dark ? UfuqTheme.ink : .secondary)

                Text(badgeText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(badgeColor)
            }
        }
    }



    // MARK: - Data Loading

    @MainActor
    private func loadBlockers() async {
        guard !isPreview, let uid = authentication.account?.id, authentication.role == .coordinator else {
            blockerStore.clear()
            return
        }
        await blockerStore.load(uid: uid)
    }

    @MainActor
    private func load() async {
        if isPreview {
            #if DEBUG
            switch previewMode {
            case .populated:
                snapshot = .previewPopulated
            case .emptyQueue:
                snapshot = .previewEmptyQueue
            case .none:
                snapshot = nil
            }
            #else
            snapshot = nil
            #endif
            errorMessage = nil
            isLoading = false
            return
        }

        let request = UUID()
        overviewRequestID = request
        errorMessage = nil
        isLoading = true
        defer { if overviewRequestID == request { isLoading = false } }

        guard let account = authentication.account,
              authentication.role == .coordinator else {
            snapshot = nil
            errorMessage = "Sign in with an authorized coordinator account to load cohort monitoring data."
            return
        }

        do {
            let finalSnapshot = try await CoordinatorDashboardService().fetchSnapshot(uid: account.id)
            guard !Task.isCancelled, overviewRequestID == request,
                  authentication.account?.id == account.id,
                  authentication.role == .coordinator else { return }
            snapshot = finalSnapshot
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, overviewRequestID == request else { return }
            snapshot = nil
            errorMessage = CoordinatorDashboardService.loadMessage(for: error)
        }
    }

    @MainActor
    private func loadCounts() async {
        let requestID = UUID()
        countRequestID = requestID
        isLoadingCounts = true
        countsError = nil
        defer { if countRequestID == requestID { isLoadingCounts = false } }

        if isPreview {
            #if DEBUG
            let preview = previewMode == .populated
                ? CoordinatorOverviewSnapshot.previewPopulated : .previewEmptyQueue
            studentCount = preview.studentsCount
            projectCount = preview.projectsCount
            supervisorCount = preview.observedSupervisors.count
            #endif
            return
        }

        guard let account = authentication.account, authentication.role == .coordinator else {
            studentCount = nil
            projectCount = nil
            supervisorCount = nil
            partnerCount = nil
            countsError = "Sign in to load totals."
            return
        }
        if countAccountID != account.id {
            countAccountID = account.id
            studentCount = nil
            projectCount = nil
            supervisorCount = nil
            partnerCount = nil
        }

        func isCurrent() -> Bool {
            !Task.isCancelled && countRequestID == requestID &&
                authentication.account?.id == account.id && authentication.role == .coordinator
        }

        var failed = false
        do {
            let partners = try await FirebasePartnerDirectoryService().activePartners()
            guard isCurrent() else { return }
            partnerCount = partners.count
        } catch {
            guard isCurrent() else { return }
            partnerCount = nil
            failed = true
        }
        do {
            let projects = try await FirebaseProjectService().projects(uid: account.id, role: .coordinator)
            guard isCurrent() else { return }
            projectCount = projects.filter { $0.status == .active }.count
        } catch {
            guard isCurrent() else { return }
            projectCount = nil
            failed = true
        }

        let service = FirebaseAcademicAccessService()
        do {
            let catalogue = try await service.catalogue(includeInactiveCohorts: true)
            let cohortIDs = catalogue.cohorts.map(\.id)
            do {
                let students = try await service.activeAcademicAccounts(cohortIDs: cohortIDs, role: .student)
                guard isCurrent() else { return }
                studentCount = students.count
            } catch {
                guard isCurrent() else { return }
                studentCount = nil
                failed = true
            }
            do {
                let supervisors = try await service.activeAcademicAccounts(cohortIDs: cohortIDs, role: .supervisor)
                guard isCurrent() else { return }
                supervisorCount = supervisors.count
            } catch {
                guard isCurrent() else { return }
                supervisorCount = nil
                failed = true
            }
        } catch {
            guard isCurrent() else { return }
            studentCount = nil
            supervisorCount = nil
            failed = true
        }
        guard isCurrent() else { return }
        countsError = failed ? "Some totals couldn’t be loaded." : nil
    }
}

private struct CoordinatorManagementSection: View {
    let isPreview: Bool
    let refreshID: Int
    @Bindable var blockerStore: CoordinatorBlockerStore

    @Environment(AuthenticatedSession.self) private var session
    @Environment(\.colorScheme) private var colorScheme
    @State private var pendingMeetingCount: Int?
    let registrationCount: Int?
    @State private var countsUnavailable = false
    @State private var requestID = UUID()

    private var taskKey: String {
        "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")-\(CoordinatorRefreshCenter.shared.revision)-\(refreshID)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            UfuqManagementList(title: "FOLLOW-UP") {
                NavigationLink {
                    MeetingsView()
                } label: {
                    UfuqManagementRow(title: "Meetings", symbol: "calendar", color: UfuqTheme.action, count: pendingMeetingCount)
                }
                UfuqManagementDivider()
                NavigationLink {
                    CoordinatorBlockerQueueView(store: blockerStore)
                        .onDisappear {
                            Task {
                                if let uid = session.account?.id, session.role == .coordinator {
                                    await blockerStore.load(uid: uid)
                                } else {
                                    blockerStore.clear()
                                }
                            }
                        }
                } label: {
                    UfuqManagementRow(title: "Escalated blockers", symbol: "arrow.up.circle",
                                      color: UfuqTheme.destructive,
                                      count: blockerStore.hasLoaded ? blockerStore.openItems.count : nil)
                }
            }

            UfuqManagementList(title: "MANAGEMENT") {
                NavigationLink {
                    AcademicDirectoryView(role: .student)
                } label: {
                    UfuqManagementRow(title: "Students", symbol: "person.2", color: UfuqTheme.action)
                }
                UfuqManagementDivider()
                NavigationLink {
                    AcademicDirectoryView(role: .supervisor)
                } label: {
                    UfuqManagementRow(title: "Academic supervisors", symbol: "person.badge.shield.checkmark", color: UfuqTheme.managementPeriwinkle)
                }
                UfuqManagementDivider()
                NavigationLink {
                    PartnerDirectoryView()
                        .onDisappear { Task { await loadPendingCounts() } }
                } label: {
                    UfuqManagementRow(title: "Industry partners", symbol: "building.2.crop.circle",
                                      color: UfuqTheme.managementSand,
                                      count: registrationCount)
                }
                UfuqManagementDivider()
                NavigationLink {
                    ManageCohortsView()
                } label: {
                    UfuqManagementRow(title: "Cohorts", symbol: "person.3", color: UfuqTheme.managementSage)
                }
                UfuqManagementDivider()
                NavigationLink {
                    StructureView(presentation: .pushed)
                } label: {
                    UfuqManagementRow(title: "CLP structure", symbol: "list.bullet.indent", color: UfuqTheme.managementRose)
                }
            }

            if countsUnavailable {
                HStack {
                    Label("Some counts unavailable", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                    Spacer()
                    Button("Retry") { Task { await loadPendingCounts() } }
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, UfuqTheme.contentSpacing)
            }
        }
        .task(id: taskKey) { await loadPendingCounts() }
    }

    @MainActor
    private func loadPendingCounts() async {
        let currentRequest = UUID()
        requestID = currentRequest
        countsUnavailable = false
        guard !isPreview, let uid = session.account?.id, session.role == .coordinator else { return }

        func isCurrent() -> Bool {
            !Task.isCancelled && requestID == currentRequest &&
                session.account?.id == uid && session.role == .coordinator
        }

        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: .coordinator)
                .filter { $0.status == .active }
            let meetings = try await FirebaseTeamMeetingService().load(projects: projects, uid: uid, coordinator: true)
            guard isCurrent() else { return }
            let now = Date()
            pendingMeetingCount = MeetingDashboardCounts(states: meetings.map {
                $0.listState(uid: uid, active: true, at: now)
            }).awaitingResponse
        } catch {
            guard isCurrent() else { return }
            pendingMeetingCount = nil
            countsUnavailable = true
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Light Mode — Populated") {
    NavigationStack {
        CoordinatorView(previewMode: .populated)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Dark Mode — Populated") {
    NavigationStack {
        CoordinatorView(previewMode: .populated)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Light Mode — Empty Queue") {
    NavigationStack {
        CoordinatorView(previewMode: .emptyQueue)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Dark Mode — Empty Queue") {
    NavigationStack {
        CoordinatorView(previewMode: .emptyQueue)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}
#endif
