//
//  ReviewsView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 03/12/2026.
//

import SwiftUI
import UfuqModels

struct ReviewsView: View {
    let isDemo: Bool

    enum ReviewFilter: String, CaseIterable {
        case all = "All"
        case awaitingReview = "Awaiting review"
        case followUp = "Follow-up"
        case overdue = "Overdue"
    }

    init(isDemo: Bool, initialFilter: ReviewFilter = .all) {
        self.isDemo = isDemo
        _selectedFilter = State(initialValue: initialFilter)
    }

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var selectedFilter: ReviewFilter = .all
    @State private var requestID = UUID()
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedStudentSummary: AssignedStudentRecord?
    @State private var visibleCount = 5

    // MARK: - Filters

    // MARK: - Derived State

    private var supervisorName: String {
        SupervisorDashboardService.displayName(for: authentication, isDemo: isDemo)
    }

    private var reviewItems: [SupervisorQueueItem] {
        snapshot?.queueItems ?? []
    }

    private var filteredItems: [SupervisorQueueItem] {
        switch selectedFilter {
        case .all:
            return reviewItems
        case .awaitingReview:
            return reviewItems.filter { $0.category == .review }
        case .followUp:
            return reviewItems.filter { $0.category == .followUp }
        case .overdue:
            return reviewItems.filter { $0.kind == .overdue }
        }
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isDemo)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                headerSection
                if let snapshot { SupervisionLoadNotice(snapshot: snapshot) }
                reviewQueueSection
                upcomingCheckInsCard
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .navigationTitle(selectedFilter == .overdue ? "Overdue checkpoints" : "Reviews")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SupervisorNameUpdates(snapshot: $snapshot, enabled: !isDemo && !isLoading))
        .task(id: sessionTaskKey) {
            await load()
        }
        .refreshable {
            await load()
        }
        .onChange(of: selectedFilter) { _, _ in visibleCount = 5 }
        .sheet(item: $selectedStudentSummary) { student in
            studentSummarySheet(student)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if selectedFilter != .overdue {
                Text(selectedFilter == .followUp ? "Follow-ups" : "Submission Reviews")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
            }

            Text(selectedFilter == .overdue
                 ? "\(supervisorName) · Checkpoints past their due date"
                 : selectedFilter == .followUp
                 ? "\(supervisorName) · Checkpoints requiring follow-up"
                 : "\(supervisorName) · Coursework awaiting review")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if isDemo {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
        }
    }

    // MARK: - Review Queue

    private var reviewQueueSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack(alignment: .firstTextBaseline) {
                Text("Review Queue")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: UfuqTheme.compactSpacing)

                Text("Priority first")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            UfuqFilterBar(
                label: "Review queue filter", selection: $selectedFilter, options: ReviewFilter.allCases,
                title: { $0.rawValue }, symbol: { filter in
                    switch filter {
                    case .all: "tray"
                    case .awaitingReview: "doc.text.magnifyingglass"
                    case .followUp: "clock.arrow.circlepath"
                    case .overdue: "calendar.badge.exclamationmark"
                    }
                }
            )

            if isLoading && snapshot == nil {
                UfuqCard {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        ProgressView()
                        Text("Loading submission reviews…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let errorMessage, snapshot == nil {
                UfuqCard {
                    Label("Unable to Load Reviews", systemImage: "exclamationmark.triangle")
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
                    selectedFilter == .overdue ? "No Overdue Checkpoints"
                        : selectedFilter == .followUp ? "No Follow-ups" : "No Submissions in This View",
                    systemImage: "checkmark.circle",
                    description: Text(
                        selectedFilter == .overdue
                            ? "There are no overdue checkpoints in this view."
                            : selectedFilter == .followUp
                            ? "There are no checkpoints requiring follow-up."
                            : reviewItems.isEmpty
                            ? "No coursework submissions currently require review across your assigned projects."
                            : "There are no coursework items matching this filter."
                    )
                )
            } else {
                ForEach(Array(filteredItems.prefix(visibleCount))) { item in
                    reviewCard(item)
                }
                UfuqPaginationControl(visibleCount: $visibleCount, total: filteredItems.count, pageSize: 5)
            }
        }
    }

    private func reviewCard(_ item: SupervisorQueueItem) -> some View {
        let statusColor = SupervisionToneStyle.color(
            for: item.statusTone,
            colorScheme: colorScheme
        )

        return UfuqCard {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                    cardHeaderText(item)
                    Spacer(minLength: UfuqTheme.compactSpacing)
                    statusText(item.statusLabel.uppercased(), color: statusColor)
                }

                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    cardHeaderText(item)
                    statusText(item.statusLabel.uppercased(), color: statusColor)
                }
            }

            Text(reviewCardTitle(for: item))
                .font(.title3.bold())

            Text(item.detailsText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            cardActions(for: item)
        }
    }

    @ViewBuilder
    private func cardActions(for item: SupervisorQueueItem) -> some View {
        switch item.kind {
        case .needsReview:
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    needsReviewActionButtons(for: item)
                }
            } else {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    needsReviewActionButtons(for: item)
                }
            }

        case .revision:
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    revisionActionButtons(for: item)
                }
            } else {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    revisionActionButtons(for: item)
                }
            }

        case .overdue:
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    overdueActionButtons(for: item)
                }
            } else {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    overdueActionButtons(for: item)
                }
            }
        }
    }

    @ViewBuilder
    private func needsReviewActionButtons(for item: SupervisorQueueItem) -> some View {
        let stage = JourneyStage.defaults.first { $0.workspaceName == item.stageName }
        if !isDemo, let stage, stage.supportsInAppSubmission {
            let title = stage == .launch ? "Review proposal" : "Review submission"
            NavigationLink {
                LaunchProposalReviewView(
                    milestoneID: item.id,
                    title: item.milestoneTitle,
                    isReflection: stage.isBiweeklyReflection,
                    onReviewed: { await load() }
                )
            } label: {
                compactMoodleButtonLabel(title: title)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title) for \(item.studentLabel)")
        } else {
            let submissionActionTitle = (isDemo || item.moodleURL != nil) ? "Go to Moodle" : "Review submission"
            NavigationLink {
                SupervisorMoodleSubmissionView(
                    item: SupervisorMoodleItem(queueItem: item),
                    isDemo: isDemo
                )
            } label: {
                compactMoodleButtonLabel(title: submissionActionTitle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(submissionActionTitle) for \(item.studentLabel)")
        }

        if !isDemo {
            NavigationLink {
                SupervisorStudentProgressView(
                    student: item.asAssignedStudentRecord,
                    isDemo: isDemo
                )
            } label: {
                compactMoodleButtonLabel(title: "Progress")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View student progress for \(item.studentLabel)")
        }
    }

    @ViewBuilder
    private func revisionActionButtons(for item: SupervisorQueueItem) -> some View {
        let submissionActionTitle = (isDemo || item.moodleURL != nil) ? "Go to Moodle" : "Review submission"
        NavigationLink {
            SupervisorMoodleSubmissionView(
                item: SupervisorMoodleItem(queueItem: item),
                isDemo: isDemo
            )
        } label: {
            Text(submissionActionTitle)
        }
        .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: false))
        .accessibilityLabel("\(submissionActionTitle) for \(item.studentLabel)")

        NavigationLink {
            SupervisorStudentProgressView(
                student: item.asAssignedStudentRecord,
                isDemo: isDemo
            )
        } label: {
            Text("Review progress")
        }
        .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
        .accessibilityLabel("Review progress for \(item.studentLabel)")
    }

    @ViewBuilder
    private func overdueActionButtons(for item: SupervisorQueueItem) -> some View {
        Button {
            selectedStudentSummary = item.asAssignedStudentRecord
        } label: {
            Text("View student")
        }
        .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: false))
        .accessibilityLabel("View student details for \(item.studentLabel)")

        NavigationLink {
            SupervisorStudentProgressView(
                student: item.asAssignedStudentRecord,
                isDemo: isDemo
            )
        } label: {
            Text("Review progress")
        }
        .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
        .accessibilityLabel("Review progress for \(item.studentLabel)")
    }

    private func compactMoodleButtonLabel(title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .foregroundStyle(UfuqTheme.ink)
            .background(
                UfuqTheme.background.opacity(colorScheme == .dark ? 0.55 : 0.7),
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    private func statusText(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
    }

    private func reviewCardTitle(for item: SupervisorQueueItem) -> String {
        switch item.kind {
        case .needsReview:
            return item.milestoneTitle
        case .revision:
            if item.applicableMilestonesCount == 0 {
                return "\(item.projectTitle) · No applicable stages"
            }
            return "\(item.projectTitle) · \(item.approvedMilestonesCount)/\(item.applicableMilestonesCount)"
        case .overdue:
            return "Checkpoint overdue"
        }
    }

    private func cardHeaderText(_ item: SupervisorQueueItem) -> some View {
        Text(
            item.kind == .revision
                ? item.studentLabel
                : "\(item.studentLabel) · \(item.projectTitle)"
        )
        .font(.caption.weight(.semibold))
        .foregroundStyle(colorScheme == .dark ? UfuqTheme.ink : .secondary)
    }

    private var upcomingCheckInsCard: some View {
        UfuqCard {
            NavigationLink { MeetingsView() } label: {
                WorkspaceRow(title: "Meetings", subtitle: "View requests and upcoming check-ins", symbol: "calendar")
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Student Summary Sheet

    private func studentSummarySheet(_ student: AssignedStudentRecord) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    UfuqCard {
                        Text(student.studentLabel)
                            .font(.title2.bold())

                        Text(student.projectTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        SupervisionStatusBadge(
                            text: student.statusLabel,
                            color: SupervisionToneStyle.color(for: student.statusTone, colorScheme: colorScheme)
                        )

                        if student.applicableMilestonesCount > 0 {
                            Text("\(student.approvedMilestonesCount) of \(student.applicableMilestonesCount) milestones approved")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("No applicable stages")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    UfuqCard {
                        Text("Current Checkpoint")
                            .font(.headline)
                        Text(student.currentMilestoneTitle)
                            .font(.subheadline.weight(.semibold))
                        Text(student.supportingText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !student.currentInstructions.isEmpty {
                            Text(student.currentInstructions)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .background {
                WorkspaceBackground()
                    .ignoresSafeArea()
            }
            .navigationTitle("Student Summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selectedStudentSummary = nil
                    }
                }
            }
        }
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
            errorMessage = "Sign in with an authorized academic supervisor account to load reviews."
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
        ReviewsView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    NavigationStack {
        ReviewsView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}
