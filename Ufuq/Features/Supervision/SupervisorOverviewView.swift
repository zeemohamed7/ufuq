//
//  SupervisorOverviewView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 29/11/2026.
//

import SwiftUI
import UfuqModels

struct SupervisorOverviewView: View {
    let isDemo: Bool
    var onShowStudents: () -> Void = {}

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedFilter: QueueFilter = .all
    @State private var selectedItem: SupervisorQueueItem?
    @State private var fullQueueSelectedItem: SupervisorQueueItem?
    @State private var attendance: [AttendanceFollowUp]?
    @State private var selectedAttendance: AttendanceFollowUp?
    @State private var fullQueueAttendance: AttendanceFollowUp?
    @State private var meetingCounts: MeetingDashboardCounts?
    @State private var meetingCountError = false
    @State private var meetingRequestID = UUID()
    @State private var selectedBlocker: BlockerQueueItem?
    @State private var fullQueueBlocker: BlockerQueueItem?
    @State private var blockerStore = SupervisorBlockerStore()
    @State private var requestID = UUID()
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = true
    @State private var errorMessage: String?

    // MARK: - Filters

    private enum QueueFilter: String, CaseIterable {
        case all = "All"
        case missed = "Missed"
        case review = "Review"
        case followUp = "Follow-up"
        case blockers = "Blockers"
    }

    private enum QueueEntry: Identifiable {
        case milestone(SupervisorQueueItem)
        case blocker(BlockerQueueItem)
        case attendance(AttendanceFollowUp)

        var prompt: String {
            switch self {
            case .blocker(let item):
                return item.report.urgency == .high ? "\(item.studentName) needs urgent help with a blocker." :
                    "\(item.studentName) needs help with a blocker."
            case .attendance(let task):
                return "Let’s record attendance for \(task.project.title)."
            case .milestone(let item):
                switch item.kind {
                case .needsReview: return "\(item.studentLabel) is waiting for your review."
                case .revision: return "Check in with \(item.studentLabel) about the revision."
                case .overdue: return "\(item.studentLabel) missed a deadline. Let’s check in."
                }
            }
        }

        var id: String {
            switch self {
            case .attendance(let item): item.id
            case .milestone(let item): "milestone/\(item.id)"
            case .blocker(let item): "blocker/\(item.id)"
            }
        }
    }

    // MARK: - Derived State

    private var queueItems: [SupervisorQueueItem] {
        snapshot?.queueItems ?? []
    }

    private var filteredItems: [QueueEntry] {
        let followUps = (attendance ?? []).map(QueueEntry.attendance)
        switch selectedFilter {
        case .all:
            // The blocker store already sorts by urgency, then newest first.
            let open = blockerStore.openItems
            let urgent = open.prefix { $0.report.urgency == .high }
            return urgent.map(QueueEntry.blocker) + queueItems.map(QueueEntry.milestone)
                + open.dropFirst(urgent.count).map(QueueEntry.blocker) + followUps
        case .missed:
            return queueItems.filter { $0.kind == .overdue }.map(QueueEntry.milestone)
        case .review:
            return queueItems.filter { $0.category == .review }.map(QueueEntry.milestone)
        case .followUp:
            return queueItems.filter { $0.category == .followUp }.map(QueueEntry.milestone) + followUps
        case .blockers:
            return blockerStore.openItems.map(QueueEntry.blocker)
        }
    }

    private var reviewColor: Color {
        colorScheme == .dark
            ? UfuqTheme.gold
            : Color(red: 0.50, green: 0.31, blue: 0.05)
    }

    private var followUpColor: Color {
        colorScheme == .dark
            ? Color(red: 1, green: 0.60, blue: 0.60)
            : Color(red: 0.72, green: 0.15, blue: 0.18)
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isDemo)-\(SupervisorRefreshCenter.shared.revision)"
    }

    // Use the full set of tasks even when the dashboard has a narrower filter.
    private var greetingEntry: QueueEntry? {
        let blocker = blockerStore.openItems.first
        if let blocker, blocker.report.urgency == .high { return .blocker(blocker) }
        if let overdue = queueItems.first(where: { $0.kind == .overdue }) { return .milestone(overdue) }
        if let review = queueItems.first(where: { $0.kind == .needsReview }) { return .milestone(review) }
        if let blocker { return .blocker(blocker) }
        if let revision = queueItems.first { return .milestone(revision) }
        return attendance?.first.map(QueueEntry.attendance)
    }

    @ViewBuilder private func supervisorGreeting(_ greeting: String) -> some View {
        let entry = greetingEntry
        let label = CrewGreeting(role: .guide, greeting: greeting, count: totalActions, prompt: entry?.prompt,
                                 incomplete: errorMessage != nil || meetingCountError || blockerStore.error != nil ||
                                     snapshot?.warnings.isEmpty == false)
        if let entry {
            Button {
                switch entry {
                case .blocker(let item): selectedBlocker = item
                case .milestone(let item): selectedItem = item
                case .attendance(let item): selectedAttendance = item
                }
            } label: { label }
            .buttonStyle(.plain)
        } else {
            label
        }
    }

    // MARK: - Main View

    var body: some View {
        DashboardPage(loading: isLoading && snapshot == nil, header: { greeting in
            supervisorGreeting(greeting)
        }) {
            if isDemo {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
            statisticsSection
            if let snapshot { SupervisionLoadNotice(snapshot: snapshot) }
            actionQueueSection
            projectToolsSection
        }
        .modifier(SupervisorNameUpdates(snapshot: $snapshot, enabled: !isDemo && !isLoading))
        .task(id: sessionTaskKey) {
            await load()
        }
        .task(id: sessionTaskKey) { await loadMeetings() }
        .onReceive(NotificationCenter.default.publisher(for: MeetingAttendanceService.changed)) { _ in
            Task { await loadMeetings() }
        }
        .task(id: sessionTaskKey) { await loadBlockers() }
        .refreshable {
            await load()
            await loadMeetings()
            await loadBlockers()
        }
        .sheet(item: $selectedItem) { item in
            studentDetails(item)
        }
    }

    // MARK: - Statistics

    private var statisticsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            UfuqDashboardKPIGrid {
                Button(action: onShowStudents) {
                    UfuqDashboardKPICard(
                        title: "Students",
                        symbol: "person.2",
                        value: statValue { !isDemo && $0.roster == nil ? "—" : "\($0.assignedStudentCount)" },
                        color: UfuqTheme.ink
                    )
                    .accessibilityHint("Opens the Students tab")
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                NavigationLink {
                    ReviewsView(isDemo: isDemo, initialFilter: .awaitingReview)
                } label: {
                    UfuqDashboardKPICard(
                        title: "Reviews",
                        symbol: "doc.text.magnifyingglass",
                        value: statValue { "\($0.pendingReviewCount)" },
                        color: reviewColor
                    )
                    .accessibilityHint("Opens submission reviews")
                }
                .buttonStyle(.plain)

                NavigationLink {
                    ReviewsView(isDemo: isDemo, initialFilter: .followUp)
                } label: {
                    UfuqDashboardKPICard(
                        title: "Follow-up",
                        symbol: "clock.arrow.circlepath",
                        value: statValue { "\($0.followUpCount)" },
                        color: followUpColor
                    )
                    .accessibilityHint("Opens checkpoints requiring follow-up")
                }
                .buttonStyle(.plain)

                NavigationLink { MeetingsView() } label: {
                    UfuqDashboardKPICard(
                        title: "Meetings",
                        symbol: "calendar",
                        value: meetingCounts.map { String($0.confirmed) } ?? "—",
                        color: UfuqTheme.action
                    )
                    .accessibilityHint("Open upcoming meetings and requests")
                }.buttonStyle(.plain)
            }
        }
    }

    private func loadMeetings() async {
        let request = UUID()
        meetingRequestID = request
        meetingCounts = nil
        attendance = nil
        meetingCountError = false
        guard !isDemo, let uid = authentication.account?.id, authentication.role == .supervisor else { return }
        do {
            let service = FirebaseMeetingService()
            let inbox = try await service.load(uid: uid, role: .supervisor)
            let team = try await FirebaseTeamMeetingService().load(projects: inbox.projects, uid: uid)
            let count = service.dashboardCounts(uid: uid, role: .supervisor, inbox: inbox, team: team)
            guard !Task.isCancelled, meetingRequestID == request,
                  authentication.account?.id == uid, authentication.role == .supervisor else { return }
            meetingCounts = count
            let pending = try await MeetingAttendanceService.followUps(inbox: inbox, team: team, uid: uid)
            guard !Task.isCancelled, meetingRequestID == request,
                  authentication.account?.id == uid, authentication.role == .supervisor else { return }
            attendance = pending
        } catch {
            guard !Task.isCancelled, meetingRequestID == request,
                  authentication.account?.id == uid, authentication.role == .supervisor else { return }
            meetingCountError = true
        }
    }

    private func loadBlockers() async {
        guard !isDemo, let uid = authentication.account?.id, authentication.role == .supervisor else {
            blockerStore.clear()
            return
        }
        await blockerStore.load(uid: uid)
    }

    private func statValue(_ formatter: (SupervisionSnapshot) -> String) -> String {
        if isLoading {
            return "…"
        }
        if let snapshot = verifiedSnapshot {
            return formatter(snapshot)
        }
        return "—"
    }

    // MARK: - Action Queue

    private var totalActions: Int? {
        guard verifiedSnapshot != nil, let blockers = isDemo ? 0 : blockerStore.openCount,
              let pending = isDemo ? 0 : attendance?.count else { return nil }
        return queueItems.count + blockers + pending
    }

    private var fullQueue: some View {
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
            await loadMeetings()
        }
        .sheet(item: $fullQueueSelectedItem) { item in
            studentDetails(item)
        }
    }

    private var actionQueueSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqActionQueueHeader { fullQueue }
            actionQueueContent(full: false)
        }
    }

    private func actionQueueContent(full: Bool) -> some View {
        VStack(
            alignment: .leading,
            spacing: UfuqTheme.contentSpacing
        ) {
            filterBar

            let includesBlockers = !isDemo && (selectedFilter == .all || selectedFilter == .blockers)
            let includesMilestones = selectedFilter != .blockers
            let waitingForBlockers = includesBlockers && blockerStore.openCount == nil
            let waitingForMilestones = includesMilestones && verifiedSnapshot == nil
            let waitingForAttendance = !isDemo && attendance == nil && (selectedFilter == .all || selectedFilter == .followUp)
            let entries = filteredItems
            if waitingForAttendance && meetingCountError {
                queueError("Couldn’t check meeting attendance.") { await loadMeetings() }
            }

            if waitingForMilestones && !isLoading {
                queueError(errorMessage ?? "Some supervision data is unavailable. Counts and actions may be incomplete.") {
                    await load()
                }
            }
            if waitingForBlockers, let error = blockerStore.error {
                queueError(error) { await loadBlockers() }
            }
            if (waitingForMilestones && isLoading) || (waitingForBlockers && blockerStore.loading) ||
                (waitingForAttendance && !meetingCountError) {
                UfuqLoadingView("Loading supervision queue…")
            }

            if !entries.isEmpty {
                let items = full ? entries : Array(entries.prefix(3))
                ForEach(items, id: \.id) { item in
                    switch item {
                    case .attendance(let task):
                        attendanceRow(task, full: full)
                    case .milestone(let milestone):
                        queueRow(milestone, full: full)
                    case .blocker(let blocker):
                        BlockerActionRow(item: blocker, presentation: .supervisorDashboard) {
                            if full { fullQueueBlocker = blocker } else { selectedBlocker = blocker }
                        }
                    }
                }
            } else if !waitingForMilestones && !waitingForBlockers && !waitingForAttendance {
                UfuqEmptyActionQueue(title: selectedFilter == .all ? "All systems clear" : "Nothing in this category", message: selectedFilter == .all
                    ? "You’re all caught up."
                    : selectedFilter == .blockers ? "No open blockers." : "There are no items in this category.")
            }
        }
        .sheet(item: full ? $fullQueueAttendance : $selectedAttendance) { task in
            NavigationStack {
                WorkspacePage(title: "Record attendance") {
                    Text(task.project.title).font(.headline)
                    Text(task.meeting.startsAt, format: .dateTime.day().month().year().hour().minute())
                    MeetingAttendanceView(meeting: task.meeting, project: task.project, names: task.names)
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { selectedAttendance = nil; fullQueueAttendance = nil }
                    }
                }
            }
        }
        .sheet(item: full ? $fullQueueBlocker : $selectedBlocker, onDismiss: {
            Task { await loadBlockers() }
        }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }

    private func attendanceRow(_ task: AttendanceFollowUp, full: Bool) -> some View {
        Button {
            if full { fullQueueAttendance = task } else { selectedAttendance = task }
        } label: {
            UfuqActionQueueCard(symbol: "calendar.badge.clock", tint: UfuqTheme.action,
                                status: "Record attendance", title: task.project.title,
                                subtitle: task.meeting.startsAt.formatted(date: .abbreviated, time: .shortened))
        }
        .buttonStyle(.plain)
    }

    private func queueError(_ message: String, retry: @escaping () async -> Void) -> some View {
        UfuqFeedback(kind: .warning, message: message) { Task { await retry() } }
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        UfuqFilterBar(
            label: "Action queue filter", selection: $selectedFilter, options: QueueFilter.allCases,
            title: filterLabel, symbol: { filter in
                switch filter {
                case .all: "tray"
                case .missed: "exclamationmark.circle"
                case .review: "doc.text.magnifyingglass"
                case .followUp: "clock.arrow.circlepath"
                case .blockers: "flag"
                }
            }
        )
    }

    private func filterLabel(_ filter: QueueFilter) -> String {
        let blockers = isDemo ? 0 : blockerStore.openCount
        let pending = isDemo ? 0 : attendance?.count
        let count: Int?
        switch filter {
        case .all:
            count = totalActions
        case .missed:
            count = snapshot?.queueItems.filter { $0.kind == .overdue }.count
        case .review:
            count = snapshot?.queueItems.filter { $0.category == .review }.count
        case .followUp:
            guard let pending else { return filter.rawValue }
            count = snapshot.map { $0.queueItems.filter { $0.category == .followUp }.count + pending }
        case .blockers:
            count = blockers
        }
        guard filter == .blockers || verifiedSnapshot != nil, let count else { return filter.rawValue }
        return "\(filter.rawValue) \(count)"
    }

    private var secondaryInk: Color {
        UfuqTheme.ink.opacity(colorScheme == .dark ? 0.80 : 0.72)
    }

    private func queueRow(_ item: SupervisorQueueItem, full: Bool) -> some View {
        let tint = SupervisionToneStyle.color(for: item.statusTone, colorScheme: colorScheme)
        let status: (symbol: String, title: String) = switch item.kind {
        case .needsReview: ("doc.text.magnifyingglass", "Submission awaiting review")
        case .revision: ("clock.arrow.circlepath", "Revision requested")
        case .overdue: ("calendar.badge.exclamationmark", "Missed update")
        }
        return Button {
            if full { fullQueueSelectedItem = item } else { selectedItem = item }
        } label: {
            UfuqActionQueueCard(symbol: status.symbol, tint: tint, status: status.title,
                                title: item.studentLabel, subtitle: item.milestoneTitle)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Student Details Sheet

    private func studentStatus(
        _ item: SupervisorQueueItem
    ) -> some View {
        let statusColor = SupervisionToneStyle.color(
            for: item.statusTone,
            colorScheme: colorScheme
        )

        return VStack(alignment: .leading, spacing: 6) {
            SupervisionStatusBadge(text: item.statusLabel, color: statusColor)

            Text(item.detailsText)
                .font(.subheadline)
                .foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func studentDetails(
        _ item: SupervisorQueueItem
    ) -> some View {
        NavigationStack {
            Group {
                if item.category == .followUp {
                    SupervisorStudentProgressView(student: item.asAssignedStudentRecord, isDemo: isDemo)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                            UfuqGlassCard {
                                Text(item.studentLabel).font(.title2.bold())
                                Text(item.projectTitle).foregroundStyle(UfuqTheme.secondaryText)
                                Text(item.milestoneTitle).font(.headline)
                                studentStatus(item)
                                CheckpointApprovalProgress(approved: item.approvedMilestonesCount,
                                                           applicable: item.applicableMilestonesCount)
                            }
                            if !item.instructions.isEmpty {
                                CheckpointProgressSection(title: "What to do") {
                                    Text(item.instructions).font(.subheadline)
                                }
                            }
                            if let submission = item.submission {
                                SupervisorSubmissionCard(submission: submission)
                            }
                            if item.submission != nil || !item.revisions.isEmpty {
                                NavigationLink {
                                    SupervisorMoodleSubmissionView(item: SupervisorMoodleItem(queueItem: item), isDemo: isDemo)
                                } label: {
                                    Text("Review submission")
                                }
                                .buttonStyle(DirectoryGlassButtonStyle())
                            } else if let moodleURL = item.moodleURL {
                                Link(destination: moodleURL) {
                                    HStack(spacing: 6) {
                                        Text("Open Moodle")
                                        Image(systemName: "arrow.up.right")
                                            .accessibilityHidden(true)
                                    }
                                }
                                .buttonStyle(DirectoryGlassButtonStyle())
                            } else {
                                UfuqGlassCard {
                                    Label("Moodle Link Unavailable", systemImage: "info.circle")
                                        .font(.headline)
                                    Text("No external Moodle URL is configured on this milestone record yet.")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(UfuqTheme.spacing)
                    }
                    .background { WorkspaceBackground() }
                    .navigationTitle("Submission details")
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selectedItem = nil
                        fullQueueSelectedItem = nil
                    }
                }
            }
        }
    }

    // MARK: - Follow-up and management

    private var projectToolsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            UfuqManagementList(title: "FOLLOW-UP") {
                NavigationLink { MeetingsView() } label: {
                    UfuqManagementRow(title: "Meetings", symbol: "calendar", color: UfuqTheme.action, count: meetingCounts?.awaitingResponse)
                }
                UfuqManagementDivider()
                NavigationLink { SupervisorBlockerQueueView(store: blockerStore) } label: {
                    UfuqManagementRow(title: "Reported blockers", symbol: "flag",
                                      color: UfuqTheme.destructive, count: blockerStore.openCount)
                }
            }

            UfuqManagementList(title: "MANAGEMENT") {
                ProjectWorkspacesLink()
                UfuqManagementDivider()
                NavigationLink {
                    ReviewsView(isDemo: isDemo, initialFilter: .awaitingReview)
                } label: {
                    UfuqManagementRow(title: "Submission reviews", symbol: "doc.text.magnifyingglass",
                                      color: reviewColor, count: verifiedSnapshot?.pendingReviewCount)
                }
                UfuqManagementDivider()
                NavigationLink {
                    ReviewsView(isDemo: isDemo, initialFilter: .overdue)
                } label: {
                    UfuqManagementRow(title: "Overdue checkpoints", symbol: "calendar.badge.exclamationmark",
                                      color: .indigo,
                                      count: verifiedSnapshot.map { $0.queueItems.filter { $0.kind == .overdue }.count })
                }
            }

            if meetingCountError || blockerStore.error != nil {
                HStack {
                    Label("Some counts unavailable", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                    Spacer()
                    Button("Retry") {
                        Task {
                            if meetingCountError { await loadMeetings() }
                            if blockerStore.error != nil { await loadBlockers() }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, UfuqTheme.contentSpacing)
            }
        }
    }

    private var verifiedSnapshot: SupervisionSnapshot? {
        guard let snapshot, !snapshot.isLoadingDetails, snapshot.warnings.isEmpty else { return nil }
        return snapshot
    }

    // MARK: - Data Loading

    @MainActor
    private func load() async {
        if isDemo {
            #if DEBUG
            snapshot = .previewSample
            #else
            snapshot = nil
            #endif
            errorMessage = nil
            isLoading = false
            return
        }

        let request = UUID()
        requestID = request
        snapshot = nil
        errorMessage = nil
        isLoading = true
        defer { if requestID == request { isLoading = false } }

        guard let account = authentication.account,
              authentication.role == .supervisor else {
            snapshot = nil
            errorMessage = "Sign in with an authorized academic supervisor account to load supervision data."
            return
        }

        do {
            let loaded = try await SupervisorDashboardService().fetchSnapshot(uid: account.id) { partial in
                guard !Task.isCancelled, requestID == request,
                      authentication.account?.id == account.id, authentication.role == .supervisor else { return }
                snapshot = partial
            }
            guard !Task.isCancelled, requestID == request, authentication.account?.id == account.id,
                  authentication.role == .supervisor else { return }
            snapshot = loaded
        } catch {
            guard !Task.isCancelled, requestID == request,
                  authentication.account?.id == account.id, authentication.role == .supervisor else { return }
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Previews

#Preview("Light Mode") {
    NavigationStack {
        SupervisorOverviewView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    NavigationStack {
        SupervisorOverviewView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}
