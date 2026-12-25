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
    }

    private let previewMode: PreviewMode

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var snapshot: CoordinatorOverviewSnapshot?
    @State private var studentCount: Int?
    @State private var projectCount: Int?
    @State private var supervisorCount: Int?
    @State private var partnerCount: Int?
    @State private var isLoading = false
    @State private var isLoadingCounts = true
    @State private var errorMessage: String?
    @State private var countsError: String?
    @State private var countRequestID = UUID()
    @State private var countAccountID: String?
    @State private var managementRefreshID = 0
    @State private var blockerStore = CoordinatorBlockerStore()
    @State private var selectedFilter: ActionFilter = .all
    @State private var selectedBlocker: BlockerQueueItem?
    @State private var fullQueueBlocker: BlockerQueueItem?
    @State private var fullQueueAssignment: CoordinatorUnassignedProjectItem?
    @State private var fullQueueConfirmation: SupervisorAssignmentConfirmation?

    @State private var assigningSupervisor: CoordinatorUnassignedProjectItem?
    @State private var selectedStudentItem: CoordinatorOverdueCheckpointItem?
    @State private var assignmentConfirmation: SupervisorAssignmentConfirmation?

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

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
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
                                             blockerStore: blockerStore)
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .workspaceScreenTitle("Home", presentation: .root)
        .task(id: sessionTaskKey) {
            await load()
        }
        .task(id: sessionTaskKey) {
            await loadCounts()
        }
        .task(id: sessionTaskKey) {
            await loadBlockers()
        }
        .refreshable {
            managementRefreshID += 1
            await loadCounts()
            await load()
            await loadBlockers()
        }
        .sheet(item: $assigningSupervisor) { item in
            CoordinatorAssignSupervisorView(
                item: item,
                observedSupervisors: snapshot?.observedSupervisors ?? [],
                onAssigned: { confirmation in
                    assignmentConfirmation = confirmation
                }
            )
        }
        .navigationDestination(item: $selectedStudentItem) { item in
            StudentDirectoryDestination(studentID: item.student.id, cohortID: item.cohortID)
        }
        .sheet(item: $selectedBlocker, onDismiss: { Task { await loadBlockers() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
        .overlay {
            if let assignmentConfirmation {
                SupervisorAssignmentConfirmationOverlay(
                    confirmation: assignmentConfirmation,
                    onDone: { self.assignmentConfirmation = nil }
                )
            }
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
                    .foregroundStyle(.white.opacity(0.78))
                Spacer()
                Label("Active", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }

            Text(snapshot?.cohortSubtitle ?? "Cohort overview")
                .font(.title2.bold())
                .foregroundStyle(.white)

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
                            .foregroundStyle(.secondary)
                    } else if let errorMessage, snapshot == nil {
                        Text("Checkpoints unavailable")
                            .font(.subheadline.weight(.semibold))
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Next checkpoint")
                            .font(.subheadline.weight(.semibold))
                        Text("Sign in as an authorized coordinator to load cohort checkpoints.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Action Queue

    private var actionQueueSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack {
                Text("Action queue")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink {
                    ScrollView {
                        actionQueueContent(full: true)
                            .padding(UfuqTheme.spacing)
                            .foregroundStyle(UfuqTheme.ink)
                    }
                    .background { WorkspaceBackground().ignoresSafeArea() }
                    .workspaceScreenTitle("Action queue", presentation: .pushed)
                    .refreshable {
                        await load()
                        await loadBlockers()
                    }
                    .sheet(item: $fullQueueAssignment) { item in
                        CoordinatorAssignSupervisorView(
                            item: item, observedSupervisors: snapshot?.observedSupervisors ?? [],
                            onAssigned: { fullQueueConfirmation = $0 }
                        )
                    }
                    .sheet(item: $fullQueueBlocker, onDismiss: { Task { await loadBlockers() } }) { item in
                        ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
                    }
                    .overlay {
                        if let fullQueueConfirmation {
                            SupervisorAssignmentConfirmationOverlay(
                                confirmation: fullQueueConfirmation,
                                onDone: { self.fullQueueConfirmation = nil }
                            )
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("View all")
                        Image(systemName: "chevron.right").accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                }
            }
            actionQueueContent(full: false)
        }
    }

    private func actionQueueContent(full: Bool) -> some View {
        let showAssignments = selectedFilter != .blockers
        let showBlockers = selectedFilter != .unassigned
        let allProjects = showAssignments ? actionItems : []
        let allBlockers = showBlockers ? blockerStore.openItems : []
        let blockers = full ? allBlockers : Array(allBlockers.prefix(3))
        let projects = full ? allProjects : Array(allProjects.prefix(max(0, 3 - blockers.count)))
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
                    }
                }
            )

            if assignmentsLoading || blockersLoading {
                UfuqLoadingView("Loading actions…").font(.subheadline)
            }
            if assignmentsFailed {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Label("Unable to load assignments", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    if let errorMessage { Text(errorMessage).font(.caption).foregroundStyle(.secondary) }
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
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !blockers.isEmpty || !projects.isEmpty {
                UfuqGlassCard {
                    ForEach(Array(blockers.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider() }
                        blockerAction(item, full: full)
                    }
                    ForEach(Array(projects.enumerated()), id: \.element.id) { index, item in
                        if !blockers.isEmpty || index > 0 { Divider() }
                        unassignedProjectCard(item, full: full)
                    }
                }
            } else if !assignmentsLoading && !blockersLoading && !assignmentsFailed && !blockersFailed {
                ContentUnavailableView(
                    selectedFilter == .all ? emptyQueueTitle : "No pending actions",
                    systemImage: "checkmark.circle",
                    description: Text(selectedFilter == .all
                        ? "No assignments or escalated blockers need your attention."
                        : "There are no items in this category.")
                )
            }
        }
    }

    private func actionFilterLabel(_ filter: ActionFilter) -> String {
        let assignmentsReady = snapshot != nil && snapshot?.isLoadingDetails == false
        let blockersReady = isPreview || blockerStore.hasLoaded
        switch filter {
        case .all:
            guard assignmentsReady && blockersReady else { return filter.rawValue }
            return "\(filter.rawValue) \(actionItems.count + blockerStore.openItems.count)"
        case .unassigned:
            guard assignmentsReady else { return filter.rawValue }
            return "\(filter.rawValue) \(actionItems.count)"
        case .blockers:
            guard blockersReady else { return filter.rawValue }
            return "\(filter.rawValue) \(blockerStore.openItems.count)"
        }
    }

    private var emptyQueueTitle: String {
        if let snapshot, snapshot.grantedCohortIDs.isEmpty && snapshot.projectsCount == 0 {
            return "No cohort assignments yet"
        }
        return "No pending actions"
    }

    // MARK: - Unassigned Project Card

    private func unassignedProjectCard(_ item: CoordinatorUnassignedProjectItem, full: Bool) -> some View {
        let assignmentColor = SupervisionToneStyle.color(for: .review, colorScheme: colorScheme)
        let studentNames = item.students.isEmpty ? "No students assigned" : item.students.map(\.label).joined(separator: ", ")
        return HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            actionIcon("person.badge.plus", color: assignmentColor)
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Supervisor access pending").font(.subheadline.weight(.semibold)).foregroundStyle(assignmentColor)
                Text(studentNames).font(.headline)
                Text("Project created \(item.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Grant project access") {
                    if full { fullQueueAssignment = item } else { assigningSupervisor = item }
                }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .accessibilityLabel("Grant project access for \(studentNames)")
            }
            Spacer(minLength: 0)
        }
    }

    private func blockerAction(_ item: BlockerQueueItem, full: Bool) -> some View {
        BlockerActionRow(item: item, presentation: .dashboard) {
            if full { fullQueueBlocker = item } else { selectedBlocker = item }
        }
    }

    private func actionIcon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: 40, height: 40)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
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
                .foregroundStyle(.secondary)

            Divider()

            responsiveActionPair {
                Button {
                    selectedStudentItem = item
                } label: {
                    Text("View student")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: false))
                .accessibilityLabel("View student details for \(item.student.label)")

                NavigationLink {
                    CoordinatorCheckpointProgressView(
                        item: item,
                        isDemo: isPreview
                    )
                } label: {
                    Text("Review progress")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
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

    @ViewBuilder
    private func responsiveActionPair<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                content()
            }
        } else {
            HStack(spacing: UfuqTheme.contentSpacing) {
                content()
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

        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        guard let account = authentication.account,
              authentication.role == .coordinator else {
            snapshot = nil
            errorMessage = "Sign in with an authorized coordinator account to load cohort monitoring data."
            return
        }

        do {
            let finalSnapshot = try await CoordinatorDashboardService().fetchSnapshot(uid: account.id) { partial in
                guard authentication.account?.id == account.id,
                      authentication.role == .coordinator else { return }
                snapshot = partial
            }
            guard authentication.account?.id == account.id,
                  authentication.role == .coordinator else { return }
            snapshot = finalSnapshot
        } catch is CancellationError {
            return
        } catch {
            snapshot = nil
            errorMessage = error.localizedDescription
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
    @State private var confirmedCount: Int?
    @State private var registrationCount: Int?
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
                    UfuqManagementRow(title: "Meetings", symbol: "calendar", color: UfuqTheme.action, count: confirmedCount)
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
                    UfuqManagementRow(title: "Academic supervisors", symbol: "person.badge.shield.checkmark", color: .blue)
                }
                UfuqManagementDivider()
                NavigationLink {
                    PartnerDirectoryView()
                        .onDisappear { Task { await loadPendingCounts() } }
                } label: {
                    UfuqManagementRow(title: "Industry partners", symbol: "building.2.crop.circle",
                                      color: SupervisionToneStyle.color(for: .review, colorScheme: colorScheme),
                                      count: registrationCount)
                }
                UfuqManagementDivider()
                NavigationLink {
                    ManageCohortsView()
                } label: {
                    UfuqManagementRow(title: "Cohorts", symbol: "person.3", color: .blue.opacity(0.7))
                }
                UfuqManagementDivider()
                NavigationLink {
                    StructureView(presentation: .pushed)
                } label: {
                    UfuqManagementRow(title: "CLP structure", symbol: "list.bullet.indent", color: .indigo)
                }
            }

            if countsUnavailable {
                HStack {
                    Label("Some counts unavailable", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
        registrationCount = nil
        confirmedCount = nil
        countsUnavailable = false
        guard !isPreview, let uid = session.account?.id, session.role == .coordinator else { return }

        func isCurrent() -> Bool {
            !Task.isCancelled && requestID == currentRequest &&
                session.account?.id == uid && session.role == .coordinator
        }

        do {
            let requests = try await FirebasePartnerRegistrationService().pendingRequests()
            guard isCurrent() else { return }
            registrationCount = requests.count
        } catch {
            guard isCurrent() else { return }
            countsUnavailable = true
        }

        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: .coordinator)
                .filter { $0.status == .active }
            let meetings = try await FirebaseTeamMeetingService().load(projects: projects, uid: uid, coordinator: true)
            guard isCurrent() else { return }
            let now = Date()
            confirmedCount = meetings.filter { $0.listState(uid: uid, active: true, at: now) == .confirmed }.count
        } catch {
            guard isCurrent() else { return }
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
