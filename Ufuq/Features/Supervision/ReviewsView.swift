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
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?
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

            if isLoading && snapshot == nil {
                UfuqGlassCard {
                    UfuqLoadingView("Loading submission reviews…")
                }
            } else if let errorMessage, snapshot == nil {
                UfuqGlassCard {
                    Label("Unable to Load Reviews", systemImage: "exclamationmark.triangle")
                        .font(.headline)

                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)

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

        return UfuqGlassCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.studentLabel)
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Text(item.projectTitle)
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                statusBadge(item.statusLabel, color: statusColor)
                    .padding(.top, 4)
            }

            Text(item.milestoneTitle)
                .font(.title3.bold())
                .fixedSize(horizontal: false, vertical: true)

            reviewCardSupportingLine(for: item, statusColor: statusColor)

            Divider()

            cardPrimaryAction(for: item)
        }
    }

    @ViewBuilder
    private func cardPrimaryAction(for item: SupervisorQueueItem) -> some View {
        switch item.kind {
        case .needsReview:
            NavigationLink {
                SupervisorMoodleSubmissionView(
                    item: SupervisorMoodleItem(queueItem: item),
                    isDemo: isDemo
                )
            } label: {
                Text("Review submission")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .accessibilityLabel("Review submission for \(item.studentLabel), \(item.milestoneTitle)")

        case .revision:
            NavigationLink {
                SupervisorMoodleSubmissionView(
                    item: SupervisorMoodleItem(queueItem: item),
                    isDemo: isDemo
                )
            } label: {
                Text("View feedback")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .accessibilityLabel("View feedback for \(item.studentLabel), \(item.milestoneTitle)")

        case .overdue:
            NavigationLink {
                SupervisorStudentProgressView(
                    student: item.asAssignedStudentRecord,
                    isDemo: isDemo
                )
            } label: {
                Text("View progress")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .accessibilityLabel("View progress for \(item.studentLabel), \(item.milestoneTitle)")
        }
    }

    private var secondaryInk: Color {
        UfuqTheme.ink.opacity(colorScheme == .dark ? 0.80 : 0.72)
    }

    private func statusBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(colorScheme == .dark ? 0.18 : 0.12), in: Capsule())
    }

    @ViewBuilder
    private func reviewCardSupportingLine(for item: SupervisorQueueItem, statusColor: Color) -> some View {
        switch item.kind {
        case .overdue:
            if let dueAt = item.dueAt {
                Text("Overdue · Due \(dueAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(statusColor)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(item.detailsText)
                    .font(.subheadline)
                    .foregroundStyle(statusColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .revision:
            let progress = item.applicableMilestonesCount > 0
                ? "\(item.approvedMilestonesCount) of \(item.applicableMilestonesCount) approved"
                : "Revision requested"
            Text("\(item.detailsText) · \(progress)")
                .font(.subheadline)
                .foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        case .needsReview:
            Text(item.detailsText)
                .font(.subheadline)
                .foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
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
