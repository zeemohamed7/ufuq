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
    @State private var meetingCount: Int?
    @State private var pendingCount: Int?
    @State private var meetingCountError = false
    @State private var meetingRequestID = UUID()
    @State private var blockerStore = SupervisorBlockerStore()
    @State private var requestID = UUID()
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?

    // MARK: - Filters

    private enum QueueFilter: String, CaseIterable {
        case all = "All"
        case missed = "Missed"
        case review = "Review"
        case followUp = "Follow-up"
    }

    // MARK: - Derived State

    private var supervisorName: String {
        SupervisorDashboardService.displayName(for: authentication, isDemo: isDemo)
    }

    private var queueItems: [SupervisorQueueItem] {
        snapshot?.queueItems ?? []
    }

    private var filteredItems: [SupervisorQueueItem] {
        switch selectedFilter {
        case .all:
            return queueItems
        case .missed:
            return queueItems.filter { $0.kind == .overdue }
        case .review:
            return queueItems.filter { $0.category == .review }
        case .followUp:
            return queueItems.filter { $0.category == .followUp }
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

    // MARK: - Main View

    var body: some View {
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: UfuqTheme.spacing
            ) {
                headerSection
                if let snapshot { SupervisionLoadNotice(snapshot: snapshot) }
                statisticsSection
                checkpointCard
                actionQueueSection
                projectToolsSection
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .workspaceScreenTitle("Home", presentation: .root)
        .modifier(SupervisorNameUpdates(snapshot: $snapshot, enabled: !isDemo && !isLoading))
        .task(id: sessionTaskKey) {
            await load()
        }
        .task(id: sessionTaskKey) { await loadMeetings() }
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

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("\(supervisorName) · Your students and priority reviews")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if isDemo {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
        }
    }

    // MARK: - Statistics

    private var statisticsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            UfuqDashboardKPIGrid {
                Button(action: onShowStudents) {
                    UfuqDashboardKPICard(
                        title: "Assigned",
                        symbol: "person.2",
                        value: statValue { "\($0.assignedStudentCount)" },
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
                        title: "Review",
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
                        title: "Check-ins",
                        symbol: "calendar",
                        value: meetingCount.map { String($0) } ?? "—",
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
        meetingCount = nil
        pendingCount = nil
        meetingCountError = false
        guard !isDemo, let uid = authentication.account?.id, authentication.role == .supervisor else { return }
        do {
            let inbox = try await FirebaseMeetingService().load(uid: uid, role: .supervisor, resolveNames: false)
            let team = try await FirebaseTeamMeetingService().load(projects: inbox.projects, uid: uid)
            guard !Task.isCancelled, meetingRequestID == request,
                  authentication.account?.id == uid, authentication.role == .supervisor else { return }
            let now = Date()
            let states = inbox.requests.map { $0.listState(uid: uid, role: .supervisor, active: inbox.active($0), at: now) } +
                team.map { $0.listState(uid: uid, active: inbox.project($0.projectID)?.status == .active, at: now) }
            meetingCount = states.filter { $0 == .confirmed }.count
            pendingCount = states.filter { $0 == .responseNeeded || $0 == .waiting }.count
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
        if isLoading && snapshot == nil {
            return "…"
        }
        if let snapshot {
            return formatter(snapshot)
        }
        return "—"
    }

    // MARK: - Checkpoint

    private var checkpointCard: some View {
        let isOverdueCheckpoint: Bool = {
            guard let date = snapshot?.nextCheckpointDate else { return false }
            return date < Date()
        }()
        return UfuqGlassCard {
            HStack(
                alignment: .center,
                spacing: UfuqTheme.contentSpacing
            ) {
                Image(systemName: isOverdueCheckpoint ? "exclamationmark.circle.fill" : "calendar.badge.clock")
                    .font(.title2)
                    .foregroundStyle(
                        isOverdueCheckpoint
                            ? SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme)
                            : UfuqTheme.action
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    if isLoading && snapshot == nil {
                        Text("Next Checkpoint")
                            .font(.subheadline.weight(.semibold))
                        Text("Checking assigned projects and milestones…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let errorMessage, snapshot == nil {
                        Text("Checkpoints Unavailable")
                            .font(.subheadline.weight(.semibold))
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let snapshot {
                        if let date = snapshot.nextCheckpointDate {
                            Text(
                                isOverdueCheckpoint
                                    ? "Overdue Checkpoint · \(date.formatted(.dateTime.day().month(.abbreviated)))"
                                    : "Next Checkpoint · \(date.formatted(.dateTime.day().month(.abbreviated)))"
                            )
                                .font(.subheadline.weight(.semibold))
                        } else {
                            Text("Next Checkpoint")
                                .font(.subheadline.weight(.semibold))
                        }

                        Text(checkpointSubtitle(for: snapshot))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Next Checkpoint")
                            .font(.subheadline.weight(.semibold))
                        Text("Sign in as an academic supervisor to load checkpoints.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }
        }
    }

    private func checkpointSubtitle(for snapshot: SupervisionSnapshot) -> String {
        if snapshot.totalMilestonesCount == 0 {
            return "No checkpoints scheduled across your assigned projects yet"
        }
        var parts: [String] = []
        let reviewCount = snapshot.pendingReviewCount
        if reviewCount > 0 {
            parts.append(reviewCount == 1 ? "1 submission waiting for review" : "\(reviewCount) submissions waiting for review")
        }
        let missedCount = snapshot.missedUpdateCount
        if missedCount > 0 {
            parts.append(missedCount == 1 ? "1 missed update" : "\(missedCount) missed updates")
        }
        if parts.isEmpty {
            return "No submissions waiting for your review"
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Action Queue

    private var actionQueueSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack {
                Text("Action Queue")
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
                    .refreshable { await load() }
                    .sheet(item: $fullQueueSelectedItem) { item in
                        studentDetails(item)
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
        VStack(
            alignment: .leading,
            spacing: UfuqTheme.contentSpacing
        ) {
            filterBar

            if isLoading && snapshot == nil {
                UfuqCard {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        ProgressView()
                        Text("Loading supervision queue…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let errorMessage, snapshot == nil {
                UfuqCard {
                    Label("Unable to Load Supervision Queue", systemImage: "exclamationmark.triangle")
                        .font(.headline)

                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Button("Try again") {
                        Task { await load() }
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                }
            } else if filteredItems.isEmpty {
                ContentUnavailableView(
                    "No Pending Actions",
                    systemImage: "checkmark.circle",
                    description: Text(
                        queueItems.isEmpty
                            ? "No assigned student milestones currently need review or revision."
                            : "There are no items in this category."
                    )
                )
            } else {
                ForEach(full ? filteredItems : Array(filteredItems.prefix(3))) { item in
                    studentCard(item, full: full)
                }
            }
        }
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
                }
            }
        )
    }

    private func filterLabel(_ filter: QueueFilter) -> String {
        guard snapshot != nil else { return filter.rawValue }
        return "\(filter.rawValue) \(filterCount(filter))"
    }

    private func filterCount(_ filter: QueueFilter) -> Int {
        switch filter {
        case .all:
            return queueItems.count
        case .missed:
            return queueItems.filter { $0.kind == .overdue }.count
        case .review:
            return queueItems.filter { $0.category == .review }.count
        case .followUp:
            return queueItems.filter { $0.category == .followUp }.count
        }
    }

    // MARK: - Student Card

    private func studentCard(_ item: SupervisorQueueItem, full: Bool) -> some View {
        UfuqCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    studentInformation(item)

                    Spacer(minLength: 0)

                    studentStatus(item)

                    studentAction(item, full: full)
                }

                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    studentInformation(item)

                    studentStatus(item)

                    studentAction(item, full: full)
                }
            }
        }
    }

    private func studentInformation(
        _ item: SupervisorQueueItem
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.studentLabel)
                .font(.subheadline.weight(.semibold))

            Text(item.projectTitle)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(item.milestoneTitle)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }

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
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func studentAction(
        _ item: SupervisorQueueItem,
        full: Bool
    ) -> some View {
        if item.category == .followUp {
            NavigationLink {
                SupervisorStudentProgressView(
                    student: item.asAssignedStudentRecord,
                    isDemo: isDemo
                )
            } label: {
                HStack(spacing: 4) {
                    Text("Progress")
                    Image(systemName: "arrow.right")
                        .accessibilityHidden(true)
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .foregroundStyle(UfuqTheme.ink)
                .background(
                    UfuqTheme.background.opacity(0.4),
                    in: RoundedRectangle(
                        cornerRadius: UfuqTheme.controlRadius
                    )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: UfuqTheme.controlRadius
                    )
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Progress details for \(item.studentLabel)")
        } else {
            Button {
                if full { fullQueueSelectedItem = item } else { selectedItem = item }
            } label: {
                HStack(spacing: 4) {
                    Text(inAppReviewStage(item) == nil ? "Moodle" : "Review")

                    Image(systemName: "arrow.up.right")
                        .accessibilityHidden(true)
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .foregroundStyle(UfuqTheme.ink)
                .background(
                    UfuqTheme.background.opacity(0.4),
                    in: RoundedRectangle(
                        cornerRadius: UfuqTheme.controlRadius
                    )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: UfuqTheme.controlRadius
                    )
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Submission details for \(item.studentLabel)")
        }
    }

    private func inAppReviewStage(_ item: SupervisorQueueItem) -> JourneyStage? {
        guard !isDemo, item.category == .review,
              let stage = JourneyStage.defaults.first(where: { $0.workspaceName == item.stageName }),
              stage.supportsInAppSubmission else { return nil }
        return stage
    }

    // MARK: - Student Details Sheet

    private func studentDetails(
        _ item: SupervisorQueueItem
    ) -> some View {
        NavigationStack {
            ScrollView {
                VStack(
                    alignment: .leading,
                    spacing: UfuqTheme.spacing
                ) {
                    UfuqCard {
                        Text(item.studentLabel)
                            .font(.title2.bold())

                        Text("\(item.projectTitle) · \(item.stageName)")
                            .foregroundStyle(.secondary)

                        Text(item.milestoneTitle)
                            .font(.subheadline.weight(.semibold))

                        Divider()

                        studentStatus(item)

                        if item.applicableMilestonesCount > 0 {
                            Text("\(item.approvedMilestonesCount) of \(item.applicableMilestonesCount) milestones approved")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("No applicable stages")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !item.instructions.isEmpty {
                        UfuqCard {
                            Text("Milestone Instructions")
                                .font(.headline)
                            Text(item.instructions)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let submission = item.submission {
                        UfuqCard {
                            Text("Latest Submission (v\(submission.version))")
                                .font(.headline)

                            Text("Submitted \(submission.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if !submission.completedWork.isEmpty {
                                Text(submission.completedWork)
                                    .font(.subheadline)
                            }

                            if !submission.individualContribution.isEmpty {
                                Text("Individual contribution: \(submission.individualContribution)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if !submission.evidenceFiles.isEmpty {
                                Divider()
                                ForEach(submission.evidenceFiles) { file in
                                    Label(
                                        "\(file.fileName) · \(ByteCountFormatter.string(fromByteCount: Int64(file.byteCount), countStyle: .file))",
                                        systemImage: "doc"
                                    )
                                    .font(.caption)
                                }
                            }
                        }
                    }

                    if item.category == .review {
                        if let stage = inAppReviewStage(item) {
                            NavigationLink {
                                LaunchProposalReviewView(milestoneID: item.id, title: item.milestoneTitle,
                                    isReflection: stage.isBiweeklyReflection, onReviewed: { await load() })
                            } label: {
                                Text("Review submission")
                            }
                            .buttonStyle(UfuqPrimaryButtonStyle())
                        } else if let moodleURL = item.moodleURL {
                            Link(destination: moodleURL) {
                                HStack(spacing: 6) {
                                    Text("Open Moodle")
                                    Image(systemName: "arrow.up.right")
                                        .accessibilityHidden(true)
                                }
                            }
                            .buttonStyle(UfuqPrimaryButtonStyle())
                        } else {
                            UfuqCard {
                                Label("Moodle Link Unavailable", systemImage: "info.circle")
                                    .font(.headline)
                                Text("No external Moodle URL is configured on this milestone record yet.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if !isDemo && inAppReviewStage(item) == nil {
                        UfuqCard {
                            Label("Review Actions Require Backend", systemImage: "lock.shield")
                                .font(.headline)
                            Text("Approving milestones or requesting changes requires trusted backend actions and cannot be performed directly from the client.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(UfuqTheme.spacing)
            }
            .background { WorkspaceBackground() }
            .navigationTitle(
                item.category == .review
                    ? "Moodle"
                    : "Student progress"
            )
            .navigationBarTitleDisplayMode(.inline)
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

    // MARK: - Existing Project Tools

    private var projectToolsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            UfuqManagementList(title: "PROJECT MANAGEMENT") {
                NavigationLink { ProjectsView() } label: {
                    UfuqManagementRow(title: "Project workspaces", symbol: "folder", color: UfuqTheme.action)
                }
                UfuqManagementDivider()
                NavigationLink { MeetingsView() } label: {
                    UfuqManagementRow(title: "Meetings", symbol: "calendar", color: .blue, count: pendingCount)
                }
            }

            UfuqManagementList(title: "REVIEWS & FOLLOW-UPS") {
                NavigationLink {
                    ReviewsView(isDemo: isDemo, initialFilter: .awaitingReview)
                } label: {
                    UfuqManagementRow(title: "Submission reviews", symbol: "doc.text.magnifyingglass",
                                      color: reviewColor, count: verifiedSnapshot?.pendingReviewCount)
                }
                UfuqManagementDivider()
                NavigationLink { SupervisorBlockerQueueView(store: blockerStore) } label: {
                    UfuqManagementRow(title: "Reported blockers", symbol: "flag",
                                      color: UfuqTheme.destructive, count: blockerStore.openCount)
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
                        .foregroundStyle(.secondary)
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
