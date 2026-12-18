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

    private let previewMode: PreviewMode

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var selectedFilter: ActionFilter = .all
    @State private var snapshot: CoordinatorOverviewSnapshot?
    @State private var supervisorCount: Int?
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var reviewingAssignment: CoordinatorUnassignedProjectItem?
    @State private var assigningSupervisor: CoordinatorUnassignedProjectItem?
    @State private var selectedStudentItem: CoordinatorOverdueCheckpointItem?
    @State private var assignmentConfirmation: SupervisorAssignmentConfirmation?

    init(previewMode: PreviewMode = .none) {
        self.previewMode = previewMode
    }

    // MARK: - Filters

    private enum ActionFilter: String, CaseIterable {
        case all = "All"
        case unassigned = "Unassigned"
    }

    // MARK: - Derived State

    private var isPreview: Bool {
        previewMode != .none
    }

    private var actionItems: [CoordinatorActionItem] {
        (snapshot?.actionItems ?? []).filter(\.isUnassigned)
    }

    private var filteredActionItems: [CoordinatorActionItem] {
        switch selectedFilter {
        case .all:
            return actionItems
        case .unassigned:
            return actionItems.filter(\.isUnassigned)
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
                headerSection
                statisticsSection

                if let snapshot, !snapshot.warnings.isEmpty {
                    warningsBanner(snapshot.warnings)
                }

                actionQueueSection

                managementSection
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: sessionTaskKey) {
            await load()
        }
        .refreshable {
            await load()
        }
        .sheet(item: $reviewingAssignment) { item in
            CoordinatorAssignmentReviewView(item: item)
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
        .sheet(item: $selectedStudentItem) { item in
            CoordinatorStudentSummaryView(item: item)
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

    private var managementSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Manage")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqCard {
                NavigationLink {
                    AcademicDirectoryView(role: .student)
                } label: {
                    managementRow(title: "Manage students", symbol: "person.2")
                }
                .buttonStyle(.plain)

                Divider()

                NavigationLink {
                    AcademicDirectoryView(role: .supervisor)
                } label: {
                    managementRow(title: "Manage academic supervisors", symbol: "person.badge.shield.checkmark")
                }
                .buttonStyle(.plain)

                Divider()

                NavigationLink {
                    CohortsView()
                } label: {
                    managementRow(title: "Manage cohorts", symbol: "person.3")
                }
                .buttonStyle(.plain)

                Divider()

                NavigationLink {
                    PartnerRegistrationReviewsView()
                } label: {
                    managementRow(title: "Review partner registrations", symbol: "building.2.crop.circle")
                }
                .buttonStyle(.plain)

                Divider()

                NavigationLink {
                    StructureView()
                } label: {
                    managementRow(title: "Manage CLP structure", symbol: "list.bullet.indent")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func managementRow(title: String, symbol: String) -> some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 28)
            Text(title)
                .font(.headline)
                .foregroundStyle(UfuqTheme.ink)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Overview")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Statistics Cards

    private var statisticsSection: some View {
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: UfuqTheme.compactSpacing))
            : AnyLayout(HStackLayout(spacing: UfuqTheme.compactSpacing))
        return layout {
            statisticCard("Students", icon: "person.2", count: snapshot?.studentsCount, color: UfuqTheme.ink)
            statisticCard("Projects", icon: "folder", count: snapshot?.projectsCount, color: UfuqTheme.action)
            statisticCard("Supervisors", icon: "person.badge.shield.checkmark", count: supervisorCount,
                          color: colorScheme == .dark ? UfuqTheme.gold : UfuqTheme.ink)
        }
    }

    private func statisticCard(_ title: String, icon: String, count: Int?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(count.map { String($0) } ?? (isLoading ? "…" : "—"))
                .font(.title.bold())
                .monospacedDigit()
                .foregroundStyle(color)
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(UfuqTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(UfuqTheme.border) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(count.map { String($0) } ?? (isLoading ? "Loading" : "Unavailable"))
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
            ? "1 unassigned student"
            : "\(snapshot.unassignedStudentsCount) unassigned students"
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
            HStack(alignment: .firstTextBaseline) {
                Text("Action queue")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: UfuqTheme.compactSpacing)

                Text("Priority first")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            filterBar

            if (isLoading && snapshot == nil) || (snapshot?.isLoadingDetails == true && actionItems.isEmpty) {
                UfuqCard {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        ProgressView()
                        Text("Loading cohort action queue…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let errorMessage, snapshot == nil {
                UfuqCard {
                    Label("Unable to load cohort overview", systemImage: "exclamationmark.triangle")
                        .font(.headline)

                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Button("Try again") {
                        Task { await load() }
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                }
            } else if filteredActionItems.isEmpty {
                UfuqCard {
                    ContentUnavailableView(
                        emptyQueueTitle,
                        systemImage: "checkmark.circle",
                        description: Text(emptyQueueDescription)
                    )
                }
            } else {
                ForEach(filteredActionItems) { item in
                    switch item {
                    case .unassignedProject(let projectItem):
                        unassignedProjectCard(projectItem)
                    case .overdueCheckpoint:
                        EmptyView()
                    }
                }
            }
        }
    }

    private var emptyQueueTitle: String {
        if let snapshot, snapshot.grantedCohortIDs.isEmpty && snapshot.projectsCount == 0 {
            return "No cohort assignments yet"
        }
        return "No pending actions"
    }

    private var emptyQueueDescription: String {
        if let snapshot, snapshot.grantedCohortIDs.isEmpty && snapshot.projectsCount == 0 {
            return "No cohort access grants or coordinator project assignments were found for your account."
        }
        if actionItems.isEmpty {
            return "All projects have assigned supervisors."
        }
        return "There are no cohort items matching this filter."
    }

    private var filterBar: some View {
        Picker("Action queue filter", selection: $selectedFilter) {
            ForEach(ActionFilter.allCases, id: \.self) { filter in
                Text(filterTitle(for: filter))
                    .tag(filter)
            }
        }
        .pickerStyle(.segmented)
    }

    private func filterTitle(for filter: ActionFilter) -> String {
        guard let snapshot, !snapshot.isLoadingDetails else {
            return filter.rawValue
        }
        let count: Int
        switch filter {
        case .all:
            count = snapshot.unassignedProjectsCount
        case .unassigned:
            count = snapshot.unassignedProjectsCount
        }
        return "\(filter.rawValue) \(count)"
    }

    // MARK: - Unassigned Project Card

    private func unassignedProjectCard(_ item: CoordinatorUnassignedProjectItem) -> some View {
        UfuqCard {
            cardHeaderRow(
                leadingText: item.projectTitle,
                badgeText: "UNASSIGNED",
                badgeColor: alertBadgeColor
            )

            Text("Supervisor match required")
                .font(.title3.bold())

            Text(item.supportingDescription)
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            responsiveActionPair {
                Button {
                    reviewingAssignment = item
                } label: {
                    Text("Review assignment")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: false))
                .accessibilityLabel("Review assignment for \(item.projectTitle)")

                Button {
                    assigningSupervisor = item
                } label: {
                    Text("Assign supervisor")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                .accessibilityLabel("Assign supervisor for \(item.projectTitle)")
            }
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
    private func load() async {
        supervisorCount = nil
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
            supervisorCount = snapshot?.observedSupervisors.count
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
            let service = FirebaseAcademicAccessService()
            var ids = Set<String>()
            for cohortID in finalSnapshot.grantedCohortIDs {
                guard !Task.isCancelled,
                      let supervisors = try? await service.activeAcademicSupervisors(cohortID: cohortID)
                else { return }
                ids.formUnion(supervisors.map(\.id))
            }
            guard !Task.isCancelled, authentication.account?.id == account.id,
                  authentication.role == .coordinator else { return }
            supervisorCount = ids.count
        } catch is CancellationError {
            return
        } catch {
            snapshot = nil
            errorMessage = error.localizedDescription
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
