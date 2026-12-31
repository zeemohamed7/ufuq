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

    @State private var selectedFilter: ReviewFilter = .all
    @State private var requestID = UUID()
    @State private var snapshotKey: String?
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedStudentSummary: AssignedStudentRecord?
    @State private var visibleCount = 5

    // MARK: - Derived State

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
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isDemo)-\(SupervisorRefreshCenter.shared.revision)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if isDemo {
                    Label("Preview data", systemImage: "eye")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.action)
                }
                if let snapshot { SupervisionLoadNotice(snapshot: snapshot) }
                reviewQueueSection
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Reviews")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SupervisorNameUpdates(snapshot: $snapshot, enabled: !isDemo && !isLoading))
        .task(id: sessionTaskKey) {
            await load()
        }
        .refreshable {
            // The scroll view can cancel its gesture task when rows change.
            await Task { @MainActor in
                await load()
            }.value
        }
        .onChange(of: selectedFilter) { _, _ in visibleCount = 5 }
        .sheet(item: $selectedStudentSummary) { student in
            studentSummarySheet(student)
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
                    .foregroundStyle(UfuqTheme.secondaryText)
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

            let incomplete = snapshot?.warnings.isEmpty == false || snapshot?.isLoadingDetails == true
            if isLoading {
                UfuqPageLoadingView("Loading submission reviews…")
            } else if let errorMessage {
                UfuqFeedback(kind: .error, message: errorMessage) { Task { await load() } }
            } else if incomplete {
                UfuqFeedback(kind: .warning, message: "Some supervision data is unavailable. Reviews may be incomplete.") {
                    Task { await load() }
                }
            }
            if filteredItems.isEmpty && !isLoading && errorMessage == nil && !incomplete {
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
            } else if !filteredItems.isEmpty {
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

        return UfuqGlassCard {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("\(item.studentLabel) · \(item.projectTitle)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText)
                statusText(item.statusLabel.uppercased(), color: statusColor)
            }

            Text(reviewCardTitle(for: item))
                .font(.title3.bold())

            Text(item.detailsText)
                .font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)

            Divider()

            cardActions(for: item)
        }
    }

    @ViewBuilder
    private func cardActions(for item: SupervisorQueueItem) -> some View {
        switch item.kind {
        case .needsReview:
            reviewAction(for: item)
                .buttonStyle(DirectoryGlassButtonStyle())
        case .revision, .overdue:
            ReviewActionPair {
                secondaryAction(for: item)
                    .buttonStyle(ReviewActionStyle(isPrimary: false))
                reviewAction(for: item)
                    .buttonStyle(DirectoryGlassButtonStyle(compact: true))
            }
        }
    }

    @ViewBuilder
    private func secondaryAction(for item: SupervisorQueueItem) -> some View {
        if item.kind == .revision {
            NavigationLink {
                SupervisorMoodleSubmissionView(item: SupervisorMoodleItem(queueItem: item), isDemo: isDemo)
            } label: {
                Text("View submission")
            }
            .accessibilityLabel("View submission for \(item.studentLabel)")
        } else {
            Button("View student") {
                selectedStudentSummary = item.asAssignedStudentRecord
            }
            .accessibilityLabel("View student details for \(item.studentLabel)")
        }
    }

    @ViewBuilder
    private func reviewAction(for item: SupervisorQueueItem) -> some View {
        switch item.kind {
        case .needsReview:
            let title = item.stageName == JourneyStage.launch.workspaceName ? "Review proposal" : "Review submission"
            NavigationLink {
                SupervisorMoodleSubmissionView(item: SupervisorMoodleItem(queueItem: item), isDemo: isDemo)
            } label: {
                Text(title)
            }
            .accessibilityLabel("\(title) for \(item.studentLabel), \(item.milestoneTitle)")
        case .revision, .overdue:
            NavigationLink {
                SupervisorStudentProgressView(student: item.asAssignedStudentRecord, isDemo: isDemo)
            } label: {
                Text("Review progress")
            }
            .accessibilityLabel("Review progress for \(item.studentLabel)")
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
                return "No applicable stages"
            }
            return "\(item.approvedMilestonesCount) of \(item.applicableMilestonesCount) milestones approved"
        case .overdue:
            return "Checkpoint overdue"
        }
    }

    // MARK: - Student Summary Sheet

    private func studentSummarySheet(_ student: AssignedStudentRecord) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    UfuqGlassCard {
                        Text(student.studentLabel)
                            .font(.title2.bold())

                        Text(student.projectTitle)
                            .font(.subheadline)
                            .foregroundStyle(UfuqTheme.secondaryText)

                        SupervisionStatusBadge(
                            text: student.statusLabel,
                            color: SupervisionToneStyle.color(for: student.statusTone, colorScheme: colorScheme)
                        )

                        if student.applicableMilestonesCount > 0 {
                            Text("\(student.approvedMilestonesCount) of \(student.applicableMilestonesCount) milestones approved")
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        } else {
                            Text("No applicable stages")
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }

                    UfuqGlassCard {
                        Text("Current Checkpoint")
                            .font(.headline)
                        Text(student.currentMilestoneTitle)
                            .font(.subheadline.weight(.semibold))
                        Text(student.supportingText)
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.secondaryText)
                        if !student.currentInstructions.isEmpty {
                            Text(student.currentInstructions)
                                .font(.subheadline)
                                .foregroundStyle(UfuqTheme.secondaryText)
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
        let key = sessionTaskKey
        if snapshotKey != key { snapshot = nil }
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
            let loaded = try await SupervisorDashboardService().fetchSnapshot(uid: account.id)
            guard !Task.isCancelled, requestID == request, authentication.account?.id == account.id,
                  authentication.role == .supervisor else { return }
            guard sessionTaskKey == key else { return }
            snapshotKey = key
            snapshot = loaded
        } catch {
            guard !Task.isCancelled, requestID == request,
                  authentication.account?.id == account.id, authentication.role == .supervisor else { return }
            snapshot = nil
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
