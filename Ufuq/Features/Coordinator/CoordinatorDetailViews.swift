//
//  CoordinatorDetailViews.swift
//  Ufuq
//
//  Created by Widad Mohamed on 11/12/2026.
//

import SwiftUI
import UfuqModels

// MARK: - Assign Supervisor Sheet

struct CoordinatorAssignSupervisorView: View {
    private let projectID: String
    private let studentIDs: Set<String>
    private let projectTitle: String
    private let cohortID: String
    private let project: Project?
    private let allowsAssignment: Bool
    private let workloads: [String: Int]
    private let focusStudent: CoordinatorStudentInfo?
    @Environment(\.showSuccess) private var showSuccess
    @State private var studentLabels: [String]
    @State private var students: [CoordinatorStudentInfo]
    @State private var loadingStudents = false
    @State private var supervisorNames: [String: String] = [:]
    @State private var removalID: String?

    init(item: CoordinatorUnassignedProjectItem, focusStudent: CoordinatorStudentInfo? = nil,
         observedSupervisors: [CoordinatorSupervisorCandidate]) {
        studentIDs = Set(item.students.map(\.id))
        projectID = item.projectID
        projectTitle = item.projectTitle
        cohortID = item.cohortID
        project = nil
        allowsAssignment = true
        self.focusStudent = focusStudent
        workloads = Dictionary(observedSupervisors.map { ($0.id, $0.activeProjectCount) }, uniquingKeysWith: max)
        var students = item.students
        if let focusStudent, !students.contains(where: { $0.id == focusStudent.id }) {
            students.append(focusStudent)
        }
        _studentLabels = State(initialValue: students.map(\.label))
        _students = State(initialValue: students)
    }

    init(project: Project, cohort: Cohort, projects: [Project]) {
        studentIDs = Set(project.studentIDs)
        projectID = project.id
        projectTitle = project.title
        cohortID = cohort.id
        self.project = project
        allowsAssignment = cohort.isActive
        focusStudent = nil
        workloads = projects.filter { $0.status == .active }.reduce(into: [:]) { counts, active in
            for id in active.supervisorIDs { counts[id, default: 0] += 1 }
        }
        _cohortName = State(initialValue: cohort.name)
        _studentLabels = State(initialValue: [])
        _students = State(initialValue: [])
        _loadingStudents = State(initialValue: !project.studentIDs.isEmpty)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var eligible: [CoordinatorSupervisorCandidate] = []
    @State private var selectedSupervisorID: String?
    @State private var isSubmitting = false
    @State private var assignmentErrorMessage: String?
    @State private var loadingSupervisors = true
    @State private var supervisorLoadError: String?
    @State private var cohortName: String?
    @State private var studentNamesUnavailable = false
    @State private var cohortNameUnavailable = false

    private var selectedCandidate: CoordinatorSupervisorCandidate? {
        eligible.first { $0.id == selectedSupervisorID }
    }
    private var primaryStudentLabel: String? {
        focusStudent?.label ?? (studentLabels.count == 1 ? studentLabels.first : nil)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    projectSummary
                    if let project, !project.supervisorIDs.isEmpty {
                        assignedSupervisors(project)
                    }
                    if allowsAssignment {
                        supervisorSelection
                    } else {
                        Label("This cohort is inactive. New assignments are paused.", systemImage: "pause.circle")
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    }

                    if let assignmentErrorMessage {
                        UfuqCard {
                            Label("Unable to complete assignment", systemImage: "exclamationmark.triangle")
                                .font(.headline)
                            Text(assignmentErrorMessage)
                                .font(.subheadline)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }

                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if allowsAssignment { assignButton }
            }
            .alert("Remove project access?", isPresented: Binding(
                get: { removalID != nil }, set: { if !$0 { removalID = nil } }
            ), presenting: removalID) { id in
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) { Task { await removeSupervisor(id) } }
            } message: { _ in
                Text("This removes the supervisor’s access to this project.")
            }
            .background {
                WorkspaceBackground()
                    .ignoresSafeArea()
            }
            .navigationTitle("Supervisor access")
            .task(id: cohortID) { if allowsAssignment { await loadSupervisors() } }
            .task(id: cohortID) { await loadSummary() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSubmitting)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isSubmitting)
    }

    private var assignButton: some View {
        Button {
            Task { await submitAssignment() }
        } label: {
            HStack(spacing: UfuqTheme.compactSpacing) {
                if isSubmitting { ProgressView() }
                Text(isSubmitting ? "Saving…" : "Grant project access")
            }
        }
        .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
        .disabled(isSubmitting || selectedCandidate == nil || projectID.isEmpty)
        .padding(.horizontal, UfuqTheme.spacing)
        .padding(.vertical, UfuqTheme.contentSpacing)
        .background(UfuqTheme.background)
    }

    private func assignedSupervisors(_ project: Project) -> some View {
        UfuqManagementList(title: "ASSIGNED · \(project.supervisorIDs.count)") {
            ForEach(project.supervisorIDs, id: \.self) { id in
                if id != project.supervisorIDs.first { Divider() }
                let name = project.supervisorDisplayName(for: id) ?? supervisorNames[id] ?? "Existing supervisor"
                HStack {
                    UserAvatar(userID: id, name: name, size: 32)
                    Text(name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Remove", role: .destructive) { removalID = id }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.destructive)
                        .accessibilityLabel("Remove \(name)")
                        .disabled(isSubmitting)
                }
                .frame(minHeight: 52)
            }
        }
    }

    @MainActor
    private func removeSupervisor(_ id: String) async {
        guard !isSubmitting, project?.supervisorIDs.contains(id) == true else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await FirebaseProjectService().setSupervisor(id, assigned: false, to: projectID)
            showSuccess("Project access removed")
            dismiss()
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
        } catch {
            assignmentErrorMessage = error.localizedDescription
        }
    }

    private var projectSummary: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text(projectTitle).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(cohortName ?? (cohortNameUnavailable ? "Cohort name unavailable" : "Loading cohort…"))
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            if loadingStudents {
                UfuqLoadingView("Loading students…")
            } else if !students.isEmpty {
                UfuqManagementList(title: "STUDENTS") {
                    ForEach(students) { student in
                        if student.id != students.first?.id { Divider() }
                        HStack(spacing: UfuqTheme.contentSpacing) {
                            UserAvatar(userID: student.id, name: student.label, size: 32)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(student.label).font(.subheadline.weight(.semibold))
                                if let number = student.studentNumber, !number.isEmpty {
                                    Text(number).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 44)
                    }
                }
            } else if studentIDs.isEmpty {
                Text("No students recorded").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
            if studentNamesUnavailable || cohortNameUnavailable {
                UfuqFeedback(kind: .warning, message: studentNamesUnavailable
                    ? "Some student names are unavailable." : "Couldn’t load the cohort name.") {
                    Task { await loadSummary() }
                }
            }
        }
    }

    private var supervisorSelection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack {
                Text("Available to add").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !loadingSupervisors && supervisorLoadError == nil {
                    Text("\(eligible.count)").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                        .accessibilityLabel("\(eligible.count) available supervisors")
                }
            }
            if loadingSupervisors {
                UfuqLoadingView("Loading supervisors…")
            } else if let supervisorLoadError {
                UfuqFeedback(kind: .error, message: supervisorLoadError) { Task { await loadSupervisors() } }
            } else if eligible.isEmpty {
                Text(project?.supervisorIDs.isEmpty == false
                     ? "No additional supervisors are available to add."
                     : "No eligible supervisors available. Check Student Details for pending assignments.")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            } else {
                UfuqGlassCard {
                    ForEach(Array(eligible.enumerated()), id: \.element.id) { index, candidate in
                        if index > 0 { Divider().padding(.leading, 52) }
                        Button {
                            selectedSupervisorID = candidate.id
                            assignmentErrorMessage = nil
                        } label: {
                            HStack(spacing: UfuqTheme.contentSpacing) {
                                supervisorAvatar(candidate)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(candidate.displayName).font(.subheadline.weight(.semibold))
                                    Text(workload(candidate)).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                                }
                                Spacer(minLength: UfuqTheme.compactSpacing)
                                Image(systemName: selectedSupervisorID == candidate.id ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selectedSupervisorID == candidate.id ? UfuqTheme.action : .secondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSubmitting)
                        .accessibilityValue(selectedSupervisorID == candidate.id ? "Selected" : "Not selected")
                    }
                }
            }
        }
    }

    private func supervisorAvatar(_ candidate: CoordinatorSupervisorCandidate) -> some View {
        UserAvatar(userID: candidate.id, name: candidate.displayName)
    }

    private func workload(_ candidate: CoordinatorSupervisorCandidate) -> String {
        switch candidate.activeProjectCount {
        case 0: "No active projects"
        case 1: "1 active project"
        default: "\(candidate.activeProjectCount) active projects"
        }
    }

    @MainActor
    private func loadSummary() async {
        if let project {
            guard !project.studentIDs.isEmpty else { return }
            loadingStudents = true
            defer { loadingStudents = false }
            do {
                let entries = try await FirebaseAcademicAccessService().academicDirectory(cohortID: cohortID, role: .student)
                guard !Task.isCancelled else { return }
                students = entries.filter { project.studentIDs.contains($0.id) }.map {
                    CoordinatorStudentInfo(id: $0.id, label: $0.displayName, studentNumber: $0.studentNumber,
                                           programme: nil, cohortID: cohortID, contactEmail: $0.email)
                }
                studentLabels = students.map(\.label)
                studentNamesUnavailable = students.count != project.studentIDs.count
            } catch {
                guard !Task.isCancelled else { return }
                studentNamesUnavailable = true
            }
            return
        }
        cohortName = nil
        cohortNameUnavailable = false
        do {
            let cohort = try await FirebaseAcademicAccessService().cohort(cohortID: cohortID)
            guard !Task.isCancelled else { return }
            cohortName = cohort.name
        } catch {
            guard !Task.isCancelled else { return }
            cohortNameUnavailable = true
        }
    }

    @MainActor
    private func loadSupervisors() async {
        loadingSupervisors = true
        supervisorLoadError = nil
        selectedSupervisorID = nil
        do {
            let entries = try await FirebaseAcademicAccessService().activeAcademicSupervisors(cohortID: cohortID)
            let allowed = try await FirebaseAcademicAccessService().supervisorsForStudents(studentIDs, cohortID: cohortID)
            guard !Task.isCancelled else { return }
            let assigned = Set(project?.supervisorIDs ?? [])
            supervisorNames = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.displayName) })
            eligible = entries.filter { allowed.contains($0.id) && !assigned.contains($0.id) }.map { entry in
                CoordinatorSupervisorCandidate(
                    id: entry.id, displayName: entry.displayName,
                    activeProjectCount: workloads[entry.id, default: 0]
                )
            }
        } catch {
            guard !Task.isCancelled else { return }
            eligible = []
            supervisorLoadError = "Could not load supervisors for this cohort."
        }
        loadingSupervisors = false
    }

    @MainActor
    private func submitAssignment() async {
        guard !isSubmitting else { return }
        guard let candidate = selectedCandidate else {
            assignmentErrorMessage = CoordinatorAssignmentError.missingSupervisor.localizedDescription
            return
        }

        isSubmitting = true
        assignmentErrorMessage = nil
        defer { isSubmitting = false }

        do {
            let confirmation = try await CoordinatorDashboardService().assignSupervisor(
                projectID: projectID,
                projectTitle: projectTitle,
                existingSupervisorIDs: project?.supervisorIDs ?? [],
                studentLabel: primaryStudentLabel,
                supervisor: candidate
            )
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
            dismiss()
            showSuccess(confirmation.message)
        } catch {
            assignmentErrorMessage = error.localizedDescription
        }
    }
}

// MARK: - Supervisor Assignment Confirmation Overlay

struct SupervisorAssignmentConfirmationOverlay: View {
    let confirmation: SupervisorAssignmentConfirmation
    let onDone: () -> Void

    var body: some View {
        UfuqConfirmationOverlay(title: "Project access granted", message: confirmation.message,
                                actionTitle: "Done", action: onDone)
    }
}

// MARK: - Confirmation Dialog Previews

#if DEBUG
#Preview("Supervisor Assignment Confirmation — Light") {
    SupervisorAssignmentConfirmationOverlay(
        confirmation: .make(
            supervisorName: "Dr Sara",
            studentLabel: "Dana Yusuf",
            projectTitle: "Community archive"
        ),
        onDone: {}
    )
    .preferredColorScheme(.light)
}

#Preview("Supervisor Assignment Confirmation — Dark") {
    SupervisorAssignmentConfirmationOverlay(
        confirmation: .make(
            supervisorName: "Dr Sara",
            studentLabel: "Dana Yusuf",
            projectTitle: "Community archive"
        ),
        onDone: {}
    )
    .preferredColorScheme(.dark)
}
#endif
