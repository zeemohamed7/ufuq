//
//  SupervisionView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 05/12/2026.
//

import SwiftUI
import UfuqModels

struct SupervisionView: View {
    let isDemo: Bool

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme

    private enum StudentFilter: String, CaseIterable {
        case all = "All"
        case missed = "Missed"
        case review = "Review"
        case revision = "Revision"
    }

    @State private var selectedFilter: StudentFilter = .all
    @State private var requestID = UUID()
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var visibleCount = 10

    init(isDemo: Bool = false) {
        self.isDemo = isDemo
    }

    private var supervisorName: String {
        SupervisorDashboardService.displayName(for: authentication, isDemo: isDemo)
    }

    private var students: [AssignedStudentRecord] {
        snapshot?.assignedStudents ?? []
    }

    private var filteredStudents: [AssignedStudentRecord] {
        switch selectedFilter {
        case .all:
            return students
        case .missed:
            return students.filter(\.hasMissedUpdate)
        case .review:
            return students.filter { $0.currentMilestoneStatus == .pendingReview }
        case .revision:
            return students.filter { $0.currentMilestoneStatus == .changesRequested }
        }
    }

    private var missedStudentsCount: Int {
        students.filter(\.hasMissedUpdate).count
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isDemo)-\(SupervisorRefreshCenter.shared.revision)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                headerSection
                if let snapshot { SupervisionLoadNotice(snapshot: snapshot) }
                studentsContentSection
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Students")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SupervisorNameUpdates(snapshot: $snapshot, enabled: !isDemo && !isLoading))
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
            Text("Assigned Students")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            if missedStudentsCount > 0 {
                Label(
                    missedStudentsCount == 1
                        ? "1 student has a missed progress update"
                        : "\(missedStudentsCount) students have missed progress updates",
                    systemImage: "exclamationmark.circle.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
            }

            if isDemo {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
        }
    }

    private var filterBar: some View {
        UfuqFilterBar(
            label: "Assigned students filter",
            selection: $selectedFilter,
            options: StudentFilter.allCases,
            title: { filter in
                guard snapshot != nil else { return filter.rawValue }
                let count: Int = switch filter {
                case .all: students.count
                case .missed: missedStudentsCount
                case .review: students.filter { $0.currentMilestoneStatus == .pendingReview }.count
                case .revision: students.filter { $0.currentMilestoneStatus == .changesRequested }.count
                }
                return "\(filter.rawValue) \(count)"
            },
            symbol: { filter in
                switch filter {
                case .all: "person.2"
                case .missed: "exclamationmark.circle"
                case .review: "doc.text.magnifyingglass"
                case .revision: "arrow.trianglehead.2.counterclockwise"
                }
            }
        )
    }

    // MARK: - Content

    @ViewBuilder
    private var studentsContentSection: some View {
        if isLoading && snapshot == nil {
            UfuqCard {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    ProgressView()
                    Text("Loading assigned students…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } else if let errorMessage, snapshot == nil {
            UfuqCard {
                Label("Unable to Load Assigned Students", systemImage: "exclamationmark.triangle")
                    .font(.headline)

                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button("Try again") {
                    Task { await load() }
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
            }
        } else if students.isEmpty {
            UfuqCard {
                ContentUnavailableView(
                    "No Assigned Students",
                    systemImage: "person.2",
                    description: Text("Students assigned to your supervision projects will appear here.")
                )
            }
        } else {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                filterBar

                if filteredStudents.isEmpty {
                    UfuqCard {
                        ContentUnavailableView(
                            "No Matching Students",
                            systemImage: "checkmark.circle",
                            description: Text("No assigned students currently match this filter.")
                        )
                    }
                } else {
                    LazyVStack(spacing: UfuqTheme.contentSpacing) {
                        ForEach(Array(filteredStudents.prefix(visibleCount))) { student in
                            StudentProgressCard(
                                name: student.studentLabel,
                                status: student.statusLabel,
                                statusColor: SupervisionToneStyle.color(for: student.statusTone, colorScheme: colorScheme),
                                project: student.projectTitle,
                                milestone: student.applicableMilestonesCount == 0
                                    ? student.supportingText : student.currentMilestoneTitle,
                                approved: student.approvedMilestonesCount,
                                total: student.applicableMilestonesCount,
                                dueAt: student.approvedMilestonesCount < student.applicableMilestonesCount
                                    ? student.currentDueAt : nil
                            ) {
                                VStack(alignment: .leading, spacing: 8) {
                                    if student.hasMissedUpdate && student.statusLabel != "Missed update" {
                                        Label(
                                            student.missedMilestonesCount == 1
                                                ? "1 missed progress update"
                                                : "\(student.missedMilestonesCount) missed progress updates",
                                            systemImage: "exclamationmark.circle.fill"
                                        )
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                                    }
                                    studentActionLink(student)
                                }
                            }
                        }
                        UfuqPaginationControl(visibleCount: $visibleCount, total: filteredStudents.count, pageSize: 10)
                    }
                }
            }
        }
    }

    private func studentActionLink(_ student: AssignedStudentRecord) -> some View {
        let stage = JourneyStage.defaults.first { $0.workspaceName == student.currentStageName }
        return VStack(spacing: 8) {
            NavigationLink {
                SupervisorStudentProgressView(student: student, isDemo: isDemo)
            } label: {
                Label("View progress", systemImage: "chart.bar")
            }
            .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: false))
            .accessibilityLabel("View progress for \(student.studentLabel)")
            if student.actionKind == .moodle {
                NavigationLink {
                    if !isDemo, let milestoneID = student.currentMilestoneID,
                       let stage, stage.supportsInAppSubmission {
                        LaunchProposalReviewView(milestoneID: milestoneID, title: student.currentMilestoneTitle,
                                                 isReflection: stage.isBiweeklyReflection, onReviewed: { await load() })
                    } else {
                        SupervisorMoodleSubmissionView(item: SupervisorMoodleItem(student: student), isDemo: isDemo)
                    }
                } label: {
                    Label("Review submission", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                .accessibilityLabel("Review submission for \(student.studentLabel)")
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
            errorMessage = "Sign in with an authorized academic supervisor account to load assigned students."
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
        SupervisionView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    NavigationStack {
        SupervisionView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}
