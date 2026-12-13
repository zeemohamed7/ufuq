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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var requestID = UUID()
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?

    init(isDemo: Bool = false) {
        self.isDemo = isDemo
    }

    private var supervisorName: String {
        SupervisorDashboardService.displayName(for: authentication, isDemo: isDemo)
    }

    private var students: [AssignedStudentRecord] {
        snapshot?.assignedStudents ?? []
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
                studentsContentSection
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Students")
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
            Text("Students")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            Text("\(supervisorName) · Assigned students")
                .font(.subheadline)
                .foregroundStyle(.secondary)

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
        } else if students.isEmpty {
            UfuqCard {
                ContentUnavailableView(
                    "No Assigned Students",
                    systemImage: "person.2",
                    description: Text("Students assigned to your supervision projects will appear here.")
                )
            }
        } else {
            studentsTableCard
        }
    }

    private var studentsTableCard: some View {
        UfuqCard {
            if !dynamicTypeSize.isAccessibilitySize {
                tableHeaderRow
                Divider()
            }

            ForEach(Array(students.enumerated()), id: \.element.id) { index, student in
                if index > 0 {
                    Divider()
                }
                studentRow(student)
            }
        }
    }

    private var tableHeaderRow: some View {
        HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
            Text("Student / Project")
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("Status")
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("Action")
                .frame(minWidth: 82, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func studentRow(_ student: AssignedStudentRecord) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                studentIdentityColumn(student)
                studentStatusColumn(student)
                studentActionLink(student)
            }
            .padding(.vertical, 4)
        } else {
            HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                studentIdentityColumn(student)
                    .frame(maxWidth: .infinity, alignment: .leading)

                studentStatusColumn(student)
                    .frame(maxWidth: .infinity, alignment: .leading)

                studentActionLink(student)
                    .frame(minWidth: 82, alignment: .trailing)
            }
            .padding(.vertical, 4)
        }
    }

    private func studentIdentityColumn(_ student: AssignedStudentRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(student.studentLabel)
                .font(.subheadline.weight(.semibold))

            Text(student.projectTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func studentStatusColumn(_ student: AssignedStudentRecord) -> some View {
        let statusColor = SupervisionToneStyle.color(
            for: student.statusTone,
            colorScheme: colorScheme
        )

        return VStack(alignment: .leading, spacing: 3) {
            Text(student.statusLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusColor)

            Text(student.supportingText)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func studentActionLink(_ student: AssignedStudentRecord) -> some View {
        NavigationLink {
            if student.actionKind == .moodle {
                SupervisorMoodleSubmissionView(
                    item: SupervisorMoodleItem(student: student),
                    isDemo: isDemo
                )
            } else {
                SupervisorStudentProgressView(
                    student: student,
                    isDemo: isDemo
                )
            }
        } label: {
            HStack(spacing: 4) {
                Text(student.actionKind == .moodle ? "Moodle" : "Progress")
                Image(systemName: student.actionKind == .moodle ? "arrow.up.right" : "arrow.right")
                    .accessibilityHidden(true)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(UfuqTheme.ink)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            student.actionKind == .moodle
                ? "Open Moodle submission for \(student.studentLabel)"
                : "View progress for \(student.studentLabel)"
        )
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
