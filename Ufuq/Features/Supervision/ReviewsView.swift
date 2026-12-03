//
//  ReviewsView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 03/12/2026.
//

import SwiftUI

struct ReviewsView: View {
    let isDemo: Bool

    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedFilter: ReviewFilter = .all

    // MARK: - Filters

    fileprivate enum ReviewFilter: String, CaseIterable {
        case all = "All"
        case awaitingReview = "Awaiting review"
        case followUp = "Follow-up"
    }

    // MARK: - Demo Data

    fileprivate struct ReviewQueueItem: Identifiable, Hashable {
        let id: Int
        let studentName: String
        let projectTitle: String
        let milestoneTitle: String
        let statusLabel: String
        let detailsText: String
        let category: ReviewFilter
        let actionKind: ActionKind

        enum ActionKind: Hashable {
            case moodle
            case followUp
        }
    }

    private let reviewItems: [ReviewQueueItem] = [
        ReviewQueueItem(
            id: 1,
            studentName: "Ali Hassan",
            projectTitle: "Smart wayfinding",
            milestoneTitle: "Project Plan milestone",
            statusLabel: "NEEDS REVIEW",
            detailsText: "2 evidence files · Moodle record · 18 Oct",
            category: .awaitingReview,
            actionKind: .moodle
        ),
        ReviewQueueItem(
            id: 2,
            studentName: "Maryam Isa",
            projectTitle: "Inclusive campus",
            milestoneTitle: "First Contact evidence",
            statusLabel: "NEEDS REVIEW",
            detailsText: "1 evidence file · Moodle record · 18 Oct",
            category: .awaitingReview,
            actionKind: .moodle
        ),
        ReviewQueueItem(
            id: 3,
            studentName: "Noor Ahmed",
            projectTitle: "Campus Companion",
            milestoneTitle: "Campus Companion · 3/7",
            statusLabel: "REVISION",
            detailsText: "Biweekly reflection 3 · Due 22 Oct",
            category: .followUp,
            actionKind: .followUp
        )
    ]

    private var filteredItems: [ReviewQueueItem] {
        switch selectedFilter {
        case .all:
            return reviewItems
        case .awaitingReview, .followUp:
            return reviewItems.filter { $0.category == selectedFilter }
        }
    }

    private var reviewColor: Color {
        colorScheme == .dark
            ? UfuqTheme.gold
            : Color(red: 0.50, green: 0.31, blue: 0.05)
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if isDemo {
                    headerSection
                    reviewQueueSection
                } else {
                    liveUnavailableSection
                }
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
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Submission reviews")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            Text("Dr House · Coursework awaiting review")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Label("Demo workspace", systemImage: "play.circle")
                .font(.caption)
                .foregroundStyle(UfuqTheme.action)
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

            if filteredItems.isEmpty {
                ContentUnavailableView(
                    "No submissions in this view",
                    systemImage: "checkmark.circle",
                    description: Text("There are no coursework items matching this filter.")
                )
            } else {
                ForEach(filteredItems) { item in
                    reviewCard(item)
                }
            }
        }
    }

    private func reviewCard(_ item: ReviewQueueItem) -> some View {
        let statusColor = item.category == .awaitingReview
            ? reviewColor
            : UfuqTheme.action

        return UfuqCard {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                    cardHeaderText(item)
                    Spacer(minLength: UfuqTheme.compactSpacing)
                    statusBadge(item.statusLabel, color: statusColor)
                }

                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    cardHeaderText(item)
                    statusBadge(item.statusLabel, color: statusColor)
                }
            }

            Text(item.milestoneTitle)
                .font(.headline)

            Text(item.detailsText)
                .font(.caption)
                .foregroundStyle(.secondary)

            NavigationLink {
                MoodleSubmissionView(item: item)
            } label: {
                reviewActionLabel(
                    title: item.actionKind == .moodle ? "Go to Moodle" : "View checkpoint",
                    symbol: item.actionKind == .moodle ? "arrow.up.right" : "arrow.right"
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                item.actionKind == .moodle
                    ? "Go to Moodle submission for \(item.studentName)"
                    : "View checkpoint submission for \(item.studentName)"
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

    private func cardHeaderText(_ item: ReviewQueueItem) -> some View {
        Text(
            item.actionKind == .moodle
                ? "\(item.studentName) · \(item.projectTitle)"
                : item.studentName
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private func statusBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, UfuqTheme.compactSpacing)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: - Live Workspace

    private var liveUnavailableSection: some View {
        ContentUnavailableView(
            "Submission reviews",
            systemImage: "checkmark.bubble",
            description: Text("Live coursework submissions awaiting review are not connected yet.")
        )
    }
}

// MARK: - Moodle Submission Screen

private struct MoodleSubmissionView: View {
    let item: ReviewsView.ReviewQueueItem

    @State private var showingDemoNotice = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                UfuqCard {
                    Text(item.studentName)
                        .font(.title3.bold())

                    Text("\(item.projectTitle) · CLP checkpoint")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text(
                        item.actionKind == .moodle
                            ? "Submitted on Moodle"
                            : "Revision requested · Checkpoint record on Moodle"
                    )
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 2)

                    Text("\(item.milestoneTitle) · \(item.detailsText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    showingDemoNotice = true
                } label: {
                    HStack(spacing: 6) {
                        Text("Open Moodle")
                        Image(systemName: "arrow.up.right")
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(UfuqPrimaryButtonStyle())

                if showingDemoNotice {
                    UfuqCard {
                        Label("Demo record", systemImage: "info.circle")
                            .font(.headline)

                        Text("No external Moodle submission URL is configured for this sample record. Verified Moodle links will open once backend integration is connected.")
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

// MARK: - Shared Background

private struct UfuqSupervisionBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            UfuqTheme.background

            RadialGradient(
                colors: [
                    UfuqTheme.accent.opacity(colorScheme == .dark ? 0.20 : 0.24),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 400
            )

            RadialGradient(
                colors: [
                    UfuqTheme.gold.opacity(0.10),
                    .clear
                ],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 300
            )
        }
    }
}

// MARK: - Previews

#Preview("Light Mode") {
    NavigationStack {
        ReviewsView(isDemo: true)
    }
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    NavigationStack {
        ReviewsView(isDemo: true)
    }
    .preferredColorScheme(.dark)
}
