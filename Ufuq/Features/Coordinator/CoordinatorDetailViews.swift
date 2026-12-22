//
//  CoordinatorDetailViews.swift
//  Ufuq
//
//  Created by Widad Mohamed on 11/12/2026.
//

import SwiftUI
import UfuqModels

// MARK: - 1. Review Assignment Sheet (Unassigned Project)

struct CoordinatorAssignmentReviewView: View {
    let item: CoordinatorUnassignedProjectItem
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    private var unassignedColor: Color {
        SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    UfuqCard {
                        Text(item.projectTitle)
                            .font(.title2.bold())

                        if !item.cohortID.isEmpty {
                            Text("Cohort · \(item.cohortID)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        SupervisionStatusBadge(text: "UNASSIGNED", color: unassignedColor)

                        Divider()

                        labeledDetail(
                            title: "Academic supervisor",
                            value: "Unassigned — supervisor match required"
                        )
                        labeledDetail(
                            title: "Project status",
                            value: item.projectStatusTitle
                        )
                        labeledDetail(
                            title: "Created",
                            value: item.createdAt.formatted(date: .abbreviated, time: .omitted)
                        )
                        labeledDetail(
                            title: "Instantiated milestones",
                            value: "\(item.totalMilestonesCount)"
                        )
                    }

                    UfuqCard {
                        Text("Assigned students (\(item.students.count))")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)

                        if item.students.isEmpty {
                            Text("No student memberships are recorded on this project yet.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(item.students.enumerated()), id: \.element.id) { index, student in
                                if index > 0 {
                                    Divider()
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(student.label)
                                        .font(.subheadline.weight(.semibold))

                                    Text("ID: \(student.displayIdentifier)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                    if let programme = student.programme, !programme.isEmpty {
                                        Text(programme)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    if let email = student.contactEmail, !email.isEmpty {
                                        Text(email)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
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
            .navigationTitle("Review assignment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func labeledDetail(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline)
        }
    }
}

// MARK: - 2. Assign Supervisor Sheet

struct CoordinatorAssignSupervisorView: View {
    private let projectID: String
    private let projectTitle: String
    private let cohortID: String
    private let project: Project?
    private let allowsAssignment: Bool
    private let workloads: [String: Int]
    private let focusStudent: CoordinatorStudentInfo?
    private let onAssigned: (SupervisorAssignmentConfirmation) -> Void
    @State private var studentLabels: [String]
    @State private var supervisorNames: [String: String] = [:]
    @State private var removalID: String?

    init(item: CoordinatorUnassignedProjectItem, focusStudent: CoordinatorStudentInfo? = nil,
         observedSupervisors: [CoordinatorSupervisorCandidate],
         onAssigned: @escaping (SupervisorAssignmentConfirmation) -> Void = { _ in }) {
        projectID = item.projectID
        projectTitle = item.projectTitle
        cohortID = item.cohortID
        project = nil
        allowsAssignment = true
        self.focusStudent = focusStudent
        self.onAssigned = onAssigned
        workloads = Dictionary(observedSupervisors.map { ($0.id, $0.activeProjectCount) }, uniquingKeysWith: max)
        var students = item.students
        if let focusStudent, !students.contains(where: { $0.id == focusStudent.id }) {
            students.append(focusStudent)
        }
        _studentLabels = State(initialValue: students.map(\.label))
    }

    init(project: Project, cohort: Cohort, projects: [Project],
         onAssigned: @escaping (SupervisorAssignmentConfirmation) -> Void) {
        projectID = project.id
        projectTitle = project.title
        cohortID = cohort.id
        self.project = project
        allowsAssignment = cohort.isActive
        focusStudent = nil
        self.onAssigned = onAssigned
        workloads = projects.filter { $0.status == .active }.reduce(into: [:]) { counts, active in
            for id in active.supervisorIDs { counts[id, default: 0] += 1 }
        }
        _cohortName = State(initialValue: cohort.name)
        let count = project.studentIDs.count
        _studentLabels = State(initialValue: count == 0 ? [] : [count == 1 ? "1 student" : "\(count) students"])
    }

    @Environment(\.dismiss) private var dismiss
    @State private var eligible: [CoordinatorSupervisorCandidate] = []
    @State private var selectedSupervisorID: String?
    @State private var isSubmitting = false
    @State private var assignmentErrorMessage: String?
    @State private var loadingSupervisors = true
    @State private var supervisorLoadError: String?
    @State private var cohortName: String?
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
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    if let assignmentErrorMessage {
                        UfuqCard {
                            Label("Unable to complete assignment", systemImage: "exclamationmark.triangle")
                                .font(.headline)
                            Text(assignmentErrorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if allowsAssignment { assignButton }
            }
            .alert("Remove supervisor assignment?", isPresented: Binding(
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
            .navigationTitle(allowsAssignment ? "Assign supervisor" : "Project supervisors")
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
                Text(isSubmitting ? "Saving…" : "Assign supervisor")
            }
        }
        .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
        .disabled(isSubmitting || selectedCandidate == nil || projectID.isEmpty)
        .padding(.horizontal, UfuqTheme.spacing)
        .padding(.vertical, UfuqTheme.contentSpacing)
        .background(UfuqTheme.background)
    }

    private func assignedSupervisors(_ project: Project) -> some View {
        UfuqManagementList(title: "ASSIGNED") {
            ForEach(project.supervisorIDs, id: \.self) { id in
                if id != project.supervisorIDs.first { Divider() }
                let name = project.supervisorDisplayName(for: id) ?? supervisorNames[id] ?? "Existing supervisor"
                HStack {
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
            dismiss()
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
        } catch {
            assignmentErrorMessage = error.localizedDescription
        }
    }

    private var projectSummary: some View {
        let studentNames = studentLabels.isEmpty ? "No students recorded" : studentLabels.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(projectTitle).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: studentLabels.count == 1 ? "person" : "person.2")
                    .accessibilityHidden(true)
                Text("\(studentNames) · \(cohortName ?? (cohortNameUnavailable ? "Cohort name unavailable" : "Loading cohort…"))")
            }
            .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var supervisorSelection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack {
                Text("Supervisors").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !loadingSupervisors && supervisorLoadError == nil {
                    Text("\(eligible.count)").font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityLabel("\(eligible.count) available supervisors")
                }
            }
            if loadingSupervisors {
                ProgressView("Loading supervisors…")
            } else if let supervisorLoadError {
                Text(supervisorLoadError).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                Button("Try again") { Task { await loadSupervisors() } }.frame(minHeight: 44)
            } else if eligible.isEmpty {
                Text("No supervisors available to assign.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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
                                    Text(workload(candidate)).font(.caption).foregroundStyle(.secondary)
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
        let initials = candidate.displayName.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
        return Text(initials)
            .font(.caption.bold())
            .foregroundStyle(UfuqTheme.action)
            .frame(width: 40, height: 40)
            .background(UfuqTheme.action.opacity(0.15), in: Circle())
            .accessibilityHidden(true)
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
            let entries = try? await FirebaseAcademicAccessService().academicDirectory(cohortID: cohortID, role: .student)
            guard !Task.isCancelled, let entries else { return }
            let names = entries.filter { project.studentIDs.contains($0.id) }.map(\.displayName)
            if names.count == project.studentIDs.count { studentLabels = names }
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
            guard !Task.isCancelled else { return }
            let assigned = Set(project?.supervisorIDs ?? [])
            supervisorNames = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.displayName) })
            eligible = entries.filter { !assigned.contains($0.id) }.map { entry in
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
            onAssigned(confirmation)
        } catch {
            assignmentErrorMessage = error.localizedDescription
        }
    }
}

// MARK: - 3. Supervisor Assignment Confirmation Overlay

struct SupervisorAssignmentConfirmationOverlay: View {
    let confirmation: SupervisorAssignmentConfirmation
    let onDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.black
                .opacity(colorScheme == .dark ? 0.66 : 0.48)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text("Supervisor assigned")
                    .font(.title3.bold())
                    .foregroundStyle(UfuqTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text(confirmation.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onDone) {
                    Text("Done")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                .padding(.top, UfuqTheme.compactSpacing)
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 360, alignment: .leading)
            .background(
                UfuqTheme.surface,
                in: RoundedRectangle(cornerRadius: UfuqTheme.radius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

// MARK: - 4. Coordinator Student Summary Sheet

struct CoordinatorStudentSummaryView: View {
    let item: CoordinatorOverdueCheckpointItem

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    init(item: CoordinatorOverdueCheckpointItem) {
        self.item = item
    }

    init(cohortRecord: CoordinatorCohortStudentRecord) {
        if let existing = cohortRecord.progressDetailItem {
            self.item = existing
        } else {
            self.item = CoordinatorOverdueCheckpointItem(
                id: cohortRecord.id,
                milestoneID: "",
                projectID: cohortRecord.projectID ?? "",
                projectTitle: cohortRecord.projectTitle ?? "No project assigned yet",
                cohortID: cohortRecord.student.cohortID ?? "",
                student: cohortRecord.student,
                supervisorSummary: cohortRecord.supervisorDisplay,
                statusBadgeText: cohortRecord.statusHeaderText,
                milestoneTitle: cohortRecord.currentMilestoneTitle,
                stageName: cohortRecord.currentStageName,
                milestoneStatusTitle: cohortRecord.statusHeaderText.capitalized,
                supportingDescription: cohortRecord.currentMilestoneTitle,
                instructions: "",
                dueAt: cohortRecord.currentDueAt,
                moodleURL: nil,
                latestSubmission: nil,
                approvedMilestones: [],
                approvedMilestonesCount: cohortRecord.approvedMilestonesCount,
                applicableMilestonesCount: cohortRecord.applicableMilestonesCount
            )
        }
    }

    private var badgeTone: SupervisionTone {
        switch item.statusBadgeText {
        case "ON TRACK":
            return .approved
        case "OVERDUE", "AT RISK", "CHECKPOINT OVERDUE", "NO SUPERVISOR":
            return .attention
        default:
            return .neutral
        }
    }

    private var statusColor: Color {
        SupervisionToneStyle.color(for: badgeTone, colorScheme: colorScheme)
    }

    private var checkpointHeading: String {
        switch item.statusBadgeText {
        case "OVERDUE", "AT RISK", "CHECKPOINT OVERDUE":
            return "Overdue checkpoint"
        default:
            return "Current checkpoint"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    UfuqCard {
                        VStack(spacing: 8) {
                            Text(initials)
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                                .frame(width: 64, height: 64)
                                .background(Color.indigo.opacity(0.55), in: Circle())
                            Text(item.student.label)
                                .font(.title2.bold())
                            Text(item.projectTitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            SupervisionStatusBadge(text: item.statusBadgeText, color: statusColor)
                            progressSegments
                            Text("\(item.approvedMilestonesCount) of \(item.applicableMilestonesCount) milestones approved")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if item.statusBadgeText != "ON TRACK" {
                                Button("Send follow-up") { }
                                    .buttonStyle(UfuqPrimaryButtonStyle())
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }

                    if !item.projectID.isEmpty {
                        UfuqCard {
                            Text(checkpointHeading)
                                .font(.headline)
                            Text("\(item.milestoneTitle) · \(item.stageName)")
                                .font(.subheadline.weight(.semibold))
                            if let dueAt = item.dueAt {
                                Text("Due \(dueAt.formatted(date: .abbreviated, time: .omitted)) · \(item.milestoneStatusTitle)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(item.milestoneStatusTitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !item.instructions.isEmpty {
                                Text(item.instructions)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    UfuqCard {
                        detailRow(title: "Student ID", value: item.student.displayIdentifier, symbol: "person.text.rectangle", tint: .yellow)
                        Divider()
                        if let email = item.student.contactEmail, !email.isEmpty {
                            detailRow(title: "Email", value: email, symbol: "envelope", tint: .teal)
                            Divider()
                        }
                        detailRow(title: "Programme", value: item.student.programme ?? "Not available", symbol: "graduationcap", tint: .purple)
                        Divider()
                        detailRow(title: "Cohort", value: item.student.cohortID ?? item.cohortID, symbol: "person.3", tint: .indigo)
                        Divider()
                        detailRow(title: "Supervisor", value: item.supervisorSummary, symbol: "person", tint: .blue)
                    }
                    if !item.cohortID.isEmpty {
                        CohortAccessCard(uid: item.student.id, cohortID: item.cohortID, role: .student,
                                         displayName: item.student.label, cohortName: "Cohort \(item.cohortID)")
                    }
                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .background {
                WorkspaceBackground()
                    .ignoresSafeArea()
            }
            .navigationTitle("Student details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func detailRow(title: String, value: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline)
            }
        }
    }

    private var initials: String {
        item.student.label.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
    }

    private var progressSegments: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(1, item.applicableMilestonesCount), id: \.self) { index in
                Capsule()
                    .fill(index < item.approvedMilestonesCount ? UfuqTheme.action : UfuqTheme.border)
                    .frame(height: 5)
            }
        }
    }
}

// MARK: - 5. Read-Only Coordinator Checkpoint Progress View

struct CoordinatorCheckpointProgressView: View {
    let item: CoordinatorOverdueCheckpointItem
    let isDemo: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var showingMoodleUnavailable = false

    private var badgeTone: SupervisionTone {
        switch item.statusBadgeText {
        case "ON TRACK":
            return .approved
        case "OVERDUE", "AT RISK", "CHECKPOINT OVERDUE", "NO SUPERVISOR":
            return .attention
        default:
            return .neutral
        }
    }

    private var statusColor: Color {
        SupervisionToneStyle.color(for: badgeTone, colorScheme: colorScheme)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                UfuqCard {
                    Text(item.student.label)
                        .font(.title2.bold())

                    Text(item.projectTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    SupervisionStatusBadge(text: item.statusBadgeText, color: statusColor)

                    if let dueAt = item.dueAt {
                        Text("\(item.milestoneTitle) · Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))")
                            .font(.subheadline.weight(.semibold))
                    } else {
                        Text(item.milestoneTitle)
                            .font(.subheadline.weight(.semibold))
                    }

                    Text("Status: \(item.milestoneStatusTitle) · Supervisor: \(item.supervisorSummary)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if item.applicableMilestonesCount > 0 {
                        Text("\(item.approvedMilestonesCount) of \(item.applicableMilestonesCount) milestones approved")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No applicable stages")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !item.instructions.isEmpty {
                        Text(item.instructions)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                evidenceSection
                approvedMilestonesSection

                if !isDemo {
                    UfuqCard {
                        Label("Read-only coordinator view", systemImage: "lock.shield")
                            .font(.headline)

                        Text("Milestone status updates, review approvals and automated follow-up notifications require trusted backend operations and are read-only on client devices.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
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
        .navigationTitle("Checkpoint progress")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var evidenceSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Evidence")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            if let submission = item.latestSubmission {
                SupervisorSubmissionCard(submission: submission)
            } else {
                UfuqCard {
                    Text("No submitted evidence record")
                        .font(.subheadline.weight(.semibold))
                    Text("No submitted revision has been recorded in Firestore for this milestone yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let moodleURL = item.moodleURL {
                Link(destination: moodleURL) {
                    HStack(spacing: 6) {
                        Text("View evidence on Moodle")
                        Image(systemName: "arrow.up.right")
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
            } else {
                Button {
                    showingMoodleUnavailable = true
                } label: {
                    HStack(spacing: 6) {
                        Text("View evidence on Moodle")
                        Image(systemName: "arrow.up.right")
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))

                if showingMoodleUnavailable {
                    UfuqCard {
                        Label("Moodle link unavailable", systemImage: "info.circle")
                            .font(.headline)
                        Text(
                            isDemo
                                ? "No external Moodle link is configured for this preview record."
                                : "No external Moodle URL is configured on this milestone record yet."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var approvedMilestonesSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Approved milestones")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqCard {
                if item.approvedMilestones.isEmpty {
                    Text("No approved milestones yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(item.approvedMilestones.enumerated()), id: \.element.id) { index, milestone in
                        if index > 0 {
                            Divider()
                        }
                        HStack(alignment: .firstTextBaseline, spacing: UfuqTheme.compactSpacing) {
                            if let date = milestone.approvedAt ?? milestone.dueAt {
                                Text(date.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            Text(milestone.title)
                                .font(.subheadline)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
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
