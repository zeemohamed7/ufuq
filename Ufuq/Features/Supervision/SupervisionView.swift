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

    @State private var requestID = UUID()
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?
    private var academicStudents: [String] {
        let visible = Set(students.map(\.studentID))
        return (snapshot?.roster ?? [:]).filter { !visible.contains($0.key) }.values.sorted()
    }
    @State private var academicLimit = 10
    @State private var visibleCount = 10

    init(isDemo: Bool = false) {
        self.isDemo = isDemo
    }

    private var supervisorName: String {
        SupervisorDashboardService.displayName(for: authentication, isDemo: isDemo)
    }

    private var students: [AssignedStudentRecord] {
        guard let snapshot else { return [] }
        guard let roster = snapshot.roster else { return snapshot.assignedStudents }
        return snapshot.assignedStudents.filter { roster[$0.studentID] != nil }
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isDemo)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                headerSection
                if !academicStudents.isEmpty {
                    Text("Awaiting placement or project access").font(.subheadline).foregroundStyle(.secondary)
                    UfuqGlassCard {
                        ForEach(academicStudents.prefix(academicLimit).indices, id: \.self) { index in
                            if index > 0 { Divider() }
                            Label(academicStudents[index], systemImage: "person")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    UfuqPaginationControl(visibleCount: $academicLimit, total: academicStudents.count, pageSize: 10)
                }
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
            Text("Assigned students")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)


            if isDemo {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
        }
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
        } else if students.isEmpty && !academicStudents.isEmpty {
            EmptyView()
        } else if students.isEmpty {
            UfuqCard {
                ContentUnavailableView(
                    "No assigned students",
                    systemImage: "person.2",
                    description: Text("Students assigned to your supervision projects will appear here.")
                )
            }
        } else {
            LazyVStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(Array(students.prefix(visibleCount))) { student in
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
                        studentActionLink(student)
                    }
                }
                UfuqPaginationControl(visibleCount: $visibleCount, total: students.count, pageSize: 10)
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
