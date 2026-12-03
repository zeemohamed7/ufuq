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

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedFilter: ReviewFilter = .all
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?

    // MARK: - Filters

    private enum ReviewFilter: String, CaseIterable {
        case all = "All"
        case awaitingReview = "Awaiting review"
        case followUp = "Follow-up"
    }

    // MARK: - Derived State

    private var supervisorName: String {
        if isDemo {
            return "Dr House"
        }
        let name = authentication.account?.displayName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Academic supervisor" : name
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
        }
    }

    private var reviewColor: Color {
        colorScheme == .dark
            ? UfuqTheme.gold
            : Color(red: 0.50, green: 0.31, blue: 0.05)
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isDemo)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                headerSection
                reviewQueueSection
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Reviews")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: sessionTaskKey) {
            await load()
        }
        .refreshable {
            await load()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Submission reviews")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            Text("\(supervisorName) · Coursework awaiting review")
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
                Text("Review queue")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: UfuqTheme.compactSpacing)

                Text("Priority first")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Review queue filter", selection: $selectedFilter) {
                ForEach(ReviewFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)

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
                    Label("Unable to load reviews", systemImage: "exclamationmark.triangle")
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
                    "No submissions in this view",
                    systemImage: "checkmark.circle",
                    description: Text(
                        reviewItems.isEmpty
                            ? "No coursework submissions currently require review across your assigned projects."
                            : "There are no coursework items matching this filter."
                    )
                )
            } else {
                ForEach(filteredItems) { item in
                    reviewCard(item)
                }
            }
        }
    }

    private func reviewCard(_ item: SupervisorQueueItem) -> some View {
        let statusColor = item.category == .review
            ? reviewColor
            : UfuqTheme.action

        return UfuqCard {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                    cardHeaderText(item)
                    Spacer(minLength: UfuqTheme.compactSpacing)
                    SupervisionStatusBadge(
                        text: item.statusLabel.uppercased(),
                        color: statusColor
                    )
                }

                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    cardHeaderText(item)
                    SupervisionStatusBadge(
                        text: item.statusLabel.uppercased(),
                        color: statusColor
                    )
                }
            }

            Text(reviewCardTitle(for: item))
                .font(.headline)

            Text(item.detailsText)
                .font(.caption)
                .foregroundStyle(.secondary)

            NavigationLink {
                MoodleSubmissionView(item: item, isDemo: isDemo)
            } label: {
                reviewActionLabel(
                    title: item.category == .review ? "Go to Moodle" : "View checkpoint",
                    symbol: item.category == .review ? "arrow.up.right" : "arrow.right"
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                item.category == .review
                    ? "Go to Moodle submission for \(item.studentLabel)"
                    : "View checkpoint submission for \(item.studentLabel)"
            )
        }
    }

    private func reviewActionLabel(title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Image(systemName: symbol)
                .accessibilityHidden(true)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .frame(minHeight: 44)
        .foregroundStyle(UfuqTheme.ink)
        .background(
            UfuqTheme.background.opacity(0.45),
            in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
        )
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func reviewCardTitle(for item: SupervisorQueueItem) -> String {
        if item.category == .review {
            return item.milestoneTitle
        }
        if item.applicableMilestonesCount == 0 {
            return "\(item.projectTitle) · No applicable stages"
        }
        return "\(item.projectTitle) · \(item.approvedMilestonesCount)/\(item.applicableMilestonesCount)"
    }

    private func cardHeaderText(_ item: SupervisorQueueItem) -> some View {
        Text(
            item.category == .review
                ? "\(item.studentLabel) · \(item.projectTitle)"
                : item.studentLabel
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)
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

        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        guard let account = authentication.account,
              authentication.role == .supervisor else {
            snapshot = nil
            errorMessage = "Sign in with an authorized academic supervisor account to load reviews."
            return
        }

        do {
            let loaded = try await SupervisorDashboardService().fetchSnapshot(uid: account.id)
            guard authentication.account?.id == account.id,
                  authentication.role == .supervisor else { return }
            snapshot = loaded
        } catch {
            snapshot = nil
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Moodle Submission Screen

private struct MoodleSubmissionView: View {
    let item: SupervisorQueueItem
    let isDemo: Bool

    @State private var showingUnavailableNotice = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                UfuqCard {
                    Text(item.studentLabel)
                        .font(.title3.bold())

                    Text("\(item.projectTitle) · \(item.stageName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text(
                        item.category == .review
                            ? "Pending supervisor review"
                            : "Revision requested"
                    )
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 2)

                    Text("\(item.milestoneTitle) · \(item.detailsText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let submission = item.submission {
                    UfuqCard {
                        Text("Submitted revision v\(submission.version)")
                            .font(.headline)

                        Text("Submitted \(submission.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if !submission.completedWork.isEmpty {
                            Text(submission.completedWork)
                                .font(.subheadline)
                        }

                        if !submission.nextAction.isEmpty {
                            Text("Next action: \(submission.nextAction)")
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

                if let moodleURL = item.moodleURL {
                    Link(destination: moodleURL) {
                        HStack(spacing: 6) {
                            Text("Open Moodle")
                            Image(systemName: "arrow.up.right")
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                } else {
                    Button {
                        showingUnavailableNotice = true
                    } label: {
                        HStack(spacing: 6) {
                            Text("Open Moodle")
                            Image(systemName: "arrow.up.right")
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle())

                    if showingUnavailableNotice {
                        UfuqCard {
                            Label("Moodle link unavailable", systemImage: "info.circle")
                                .font(.headline)

                            Text(
                                isDemo
                                    ? "No external Moodle submission URL is configured for this preview record."
                                    : "No external Moodle URL is configured on this milestone record yet."
                            )
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                if !isDemo {
                    UfuqCard {
                        Label("Review decision unavailable", systemImage: "lock.shield")
                            .font(.headline)

                        Text("Submitting formal review approvals or change requests requires trusted backend actions and is not enabled on client devices.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Moodle submission")
        .navigationBarTitleDisplayMode(.inline)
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
