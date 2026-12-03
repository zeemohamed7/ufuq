//
//  SupervisorOverviewView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 29/11/2026.
//

import SwiftUI

struct SupervisorOverviewView: View {

    let isDemo: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var selectedFilter: QueueFilter = .all
    @State private var selectedStudent: QueueItem?

    // MARK: - Filters

    private enum QueueFilter: String, CaseIterable {
        case all = "All"
        case review = "Review"
        case followUp = "Follow-up"
    }

    // MARK: - Demo Data

    private struct QueueItem: Identifiable {
        let id: Int
        let name: String
        let project: String
        let status: String
        let details: String
        let category: QueueFilter
    }

    private let queueItems: [QueueItem] = [
        QueueItem(
            id: 1,
            name: "Ali Hassan",
            project: "Smart wayfinding",
            status: "Needs review",
            details: "2 evidence files",
            category: .review
        ),
        QueueItem(
            id: 2,
            name: "Maryam Isa",
            project: "Inclusive campus",
            status: "Needs review",
            details: "1 evidence file",
            category: .review
        ),
        QueueItem(
            id: 3,
            name: "Noor Ahmed",
            project: "Campus Companion",
            status: "Revision",
            details: "Due 22 Oct",
            category: .followUp
        ),
        QueueItem(
            id: 4,
            name: "Demo Student",
            project: "Student project",
            status: "Follow-up",
            details: "Check-in required",
            category: .followUp
        )
    ]

    private var filteredItems: [QueueItem] {
        if selectedFilter == .all {
            return queueItems
        }

        return queueItems.filter {
            $0.category == selectedFilter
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

    // MARK: - Main View

    var body: some View {
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: UfuqTheme.spacing
            ) {

                if isDemo {
                    headerSection
                    statisticsSection
                    checkpointCard
                    actionQueueSection
                } else {
                    liveUnavailableSection
                }

                projectToolsSection
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            dashboardBackground
                .ignoresSafeArea()
        }
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedStudent) { student in
            studentDetails(student)
        }
    }

    // MARK: - Background

    private var dashboardBackground: some View {
        ZStack {
            UfuqTheme.background

            RadialGradient(
                colors: [
                    UfuqTheme.accent.opacity(
                        colorScheme == .dark ? 0.20 : 0.24
                    ),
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

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {

            Text("Overview")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            Text("Dr House · Your students and priority reviews")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Label("Demo workspace", systemImage: "play.circle")
                .font(.caption)
                .foregroundStyle(UfuqTheme.action)
        }
    }

    // MARK: - Statistics

    private var statisticsSection: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(
                    .flexible(),
                    spacing: UfuqTheme.compactSpacing
                ),
                count: dynamicTypeSize.isAccessibilitySize ? 2 : 4
            ),
            spacing: UfuqTheme.compactSpacing
        ) {
            statisticCard(
                title: "Assigned",
                value: "12",
                color: UfuqTheme.ink
            )

            statisticCard(
                title: "Review",
                value: "4",
                color: reviewColor
            )

            statisticCard(
                title: "Follow-up",
                value: "2",
                color: followUpColor
            )

            statisticCard(
                title: "Check-ins",
                value: "2",
                color: UfuqTheme.action
            )
        }
    }

    private func statisticCard(
        title: String,
        value: String,
        color: Color
    ) -> some View {

        VStack(alignment: .leading, spacing: 8) {

            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)

            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: 60,
            alignment: .leading
        )
        .padding(UfuqTheme.contentSpacing)
        .background(
            UfuqTheme.surface,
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
        .accessibilityElement(children: .combine)
    }

    // MARK: - Checkpoint

    private var checkpointCard: some View {
        UfuqCard {
            HStack(
                alignment: .center,
                spacing: UfuqTheme.contentSpacing
            ) {

                Image(systemName: "calendar.badge.clock")
                    .font(.title2)
                    .foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {

                    Text("Next checkpoint · 22 Oct")
                        .font(.subheadline.weight(.semibold))

                    Text("4 submissions waiting for your review")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - Action Queue

    private var actionQueueSection: some View {
        VStack(
            alignment: .leading,
            spacing: UfuqTheme.contentSpacing
        ) {

            HStack {

                Text("Action queue")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                Text("Priority first")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            filterBar

            if filteredItems.isEmpty {
                ContentUnavailableView(
                    "No pending actions",
                    systemImage: "checkmark.circle",
                    description: Text(
                        "There are no items in this category."
                    )
                )
            } else {
                ForEach(filteredItems) { student in
                    studentCard(student)
                }
            }
        }
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        Picker("Action queue filter", selection: $selectedFilter) {

            ForEach(QueueFilter.allCases, id: \.self) { filter in

                Text("\(filter.rawValue) \(filterCount(filter))")
                    .tag(filter)
            }
        }
        .pickerStyle(.segmented)
    }

    private func filterCount(_ filter: QueueFilter) -> Int {

        if filter == .all {
            return queueItems.count
        }

        return queueItems.filter {
            $0.category == filter
        }.count
    }

    // MARK: - Student Card

    private func studentCard(_ student: QueueItem) -> some View {
        UfuqCard {
            ViewThatFits(in: .horizontal) {

                HStack(spacing: UfuqTheme.contentSpacing) {

                    studentInformation(student)

                    Spacer(minLength: 0)

                    studentStatus(student)

                    studentAction(student)
                }

                VStack(alignment: .leading, spacing: 12) {

                    studentInformation(student)

                    studentStatus(student)

                    studentAction(student)
                }
            }
        }
    }

    private func studentInformation(
        _ student: QueueItem
    ) -> some View {

        VStack(alignment: .leading, spacing: 5) {

            Text(student.name)
                .font(.subheadline.weight(.semibold))

            Text(student.project)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func studentStatus(
        _ student: QueueItem
    ) -> some View {

        let statusColor = student.category == .review
            ? reviewColor
            : UfuqTheme.action

        return VStack(alignment: .leading, spacing: 6) {

            Text(student.status)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(statusColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    statusColor.opacity(0.12),
                    in: Capsule()
                )

            Text(student.details)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func studentAction(
        _ student: QueueItem
    ) -> some View {

        Button {
            selectedStudent = student
        } label: {

            HStack(spacing: 4) {

                Text(
                    student.category == .review
                        ? "Moodle"
                        : "Progress"
                )

                Image(
                    systemName: student.category == .review
                        ? "arrow.up.right"
                        : "arrow.right"
                )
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
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            student.category == .review
                ? "Moodle information for \(student.name)"
                : "Progress information for \(student.name)"
        )
    }

    // MARK: - Student Details

    private func studentDetails(
        _ student: QueueItem
    ) -> some View {

        NavigationStack {
            ScrollView {
                VStack(
                    alignment: .leading,
                    spacing: UfuqTheme.spacing
                ) {

                    UfuqCard {

                        Text(student.name)
                            .font(.title2.bold())

                        Text(student.project)
                            .foregroundStyle(.secondary)

                        Divider()

                        studentStatus(student)
                    }

                    UfuqCard {

                        Label(
                            "Demo record",
                            systemImage: "info.circle"
                        )
                        .font(.headline)

                        Text(
                            student.category == .review
                            ? "The Moodle submission link has not been configured for this sample record."
                            : "Live student progress is not connected yet."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(UfuqTheme.spacing)
            }
            .background(UfuqTheme.background)
            .navigationTitle(
                student.category == .review
                    ? "Moodle"
                    : "Student progress"
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selectedStudent = nil
                    }
                }
            }
        }
    }

    // MARK: - Live Workspace

    private var liveUnavailableSection: some View {
        ContentUnavailableView(
            "Supervision dashboard",
            systemImage: "person.2",
            description: Text(
                "Live supervision records are not connected yet."
            )
        )
    }

    // MARK: - Existing Project Tools

    private var projectToolsSection: some View {
        VStack(alignment: .leading, spacing: 0) {

            Text("Project tools")
                .font(.title2.bold())
                .padding(.bottom, UfuqTheme.compactSpacing)

            NavigationLink {
                MeetingsView()
            } label: {
                WorkspaceRow(
                    title: "Meetings",
                    subtitle: "Open supervision meeting tools.",
                    symbol: "calendar"
                )
            }
            .buttonStyle(.plain)

            Divider()

            NavigationLink {
                PublishingView()
            } label: {
                WorkspaceRow(
                    title: "Manage opportunities",
                    subtitle: "Open your opportunity postings.",
                    symbol: "square.and.pencil"
                )
            }
            .buttonStyle(.plain)

            Divider()

            NavigationLink {
                ProjectsView()
            } label: {
                WorkspaceRow(
                    title: "Project workspaces",
                    subtitle: "Open project and collaboration tools.",
                    symbol: "folder"
                )
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Previews

#Preview("Light Mode") {
    NavigationStack {
        SupervisorOverviewView(isDemo: true)
    }
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    NavigationStack {
        SupervisorOverviewView(isDemo: true)
    }
    .preferredColorScheme(.dark)
}
