import SwiftUI
import UfuqModels

struct SupervisorAssignmentsView: View {
    @State private var catalogue: AcademicAccessCatalogue?
    @State private var selectedCohortID: String?
    @State private var projects = [Project]()
    @State private var catalogueError: String?
    @State private var projectError: String?
    @State private var loadingCatalogue = true
    @State private var loadingProjects = false
    @State private var visibleCount = 10

    private let academicService = FirebaseAcademicAccessService()
    private let projectService = FirebaseProjectService()

    private var cohorts: [Cohort] {
        catalogue?.cohorts.sorted {
            if $0.name == $1.name { return $0.academicYear > $1.academicYear }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        } ?? []
    }

    var body: some View {
        WorkspacePage(title: "Supervisor Assignments") {
            WorkspaceSection(title: "Cohort") {
                if loadingCatalogue {
                    ProgressView("Loading assigned cohorts…")
                } else if let catalogueError {
                    unavailable(catalogueError) { Task { await loadCatalogue() } }
                } else if cohorts.isEmpty {
                    ContentUnavailableView(
                        "No Cohorts Available",
                        systemImage: "person.3",
                        description: Text("An authorized cohort is required to manage project assignments.")
                    )
                } else {
                    Picker("Cohort", selection: $selectedCohortID) {
                        Text("Select a cohort").tag(String?.none)
                        ForEach(cohorts) { cohort in
                            Text("\(cohort.name) · \(cohort.academicYear)\(cohort.isActive ? "" : " · Inactive")")
                                .tag(Optional(cohort.id))
                        }
                    }
                }
            }

            if let cohort = cohorts.first(where: { $0.id == selectedCohortID }) {
                if !cohort.isActive {
                    Label("This cohort is inactive. Existing assignments can be removed, but new supervisors cannot be assigned.",
                          systemImage: "pause.circle")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                WorkspaceSection(title: "Projects") {
                    if loadingProjects {
                        ProgressView("Loading cohort projects…")
                    } else if let projectError {
                        unavailable(projectError) { Task { await loadProjects() } }
                    } else if projects.isEmpty {
                        ContentUnavailableView(
                            "No Projects in This Cohort",
                            systemImage: "folder",
                            description: Text("Project assignments will appear here when projects are created.")
                        )
                    } else {
                        ForEach(Array(projects.prefix(visibleCount))) { project in
                            NavigationLink {
                                SupervisorProjectAssignmentView(
                                    project: project,
                                    cohort: cohort,
                                    onChanged: { await loadProjects() }
                                )
                            } label: {
                                WorkspaceRow(
                                    title: project.title,
                                    subtitle: projectSupervisorSummary(project),
                                    symbol: "person.2"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        UfuqPaginationControl(visibleCount: $visibleCount, total: projects.count, pageSize: 10)
                    }
                }
            }
        }
        .task(id: CoordinatorRefreshCenter.shared.revision) { await loadCatalogue() }
        .onChange(of: selectedCohortID) { _, _ in
            visibleCount = 10
            Task { await loadProjects() }
        }
        .refreshable {
            await loadCatalogue()
            await loadProjects()
        }
    }

    private func projectSupervisorSummary(_ project: Project) -> String {
        let names = project.supervisorIDs.compactMap { project.supervisorDisplayName(for: $0) }
        if !names.isEmpty { return names.joined(separator: ", ") }
        return project.supervisorIDs.isEmpty
            ? "No supervisor assigned"
            : "\(project.supervisorIDs.count) existing supervisor assignment(s)"
    }

    private func unavailable(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            ContentUnavailableView("Unable to Load Data",
                                   systemImage: "exclamationmark.triangle",
                                   description: Text(message))
            Button("Try again", action: retry).buttonStyle(WorkspaceActionStyle())
        }
    }

    @MainActor
    private func loadCatalogue() async {
        loadingCatalogue = true
        catalogueError = nil
        do {
            catalogue = try await academicService.catalogue(includeInactiveCohorts: true)
            if selectedCohortID == nil { selectedCohortID = cohorts.first?.id }
        } catch {
            catalogueError = error.localizedDescription
        }
        loadingCatalogue = false
    }

    @MainActor
    private func loadProjects() async {
        guard let selectedCohortID else {
            projects = []
            projectError = nil
            return
        }
        loadingProjects = true
        projectError = nil
        do {
            projects = try await projectService.projects(cohortID: selectedCohortID)
        } catch {
            projectError = error.localizedDescription
        }
        loadingProjects = false
    }
}

private struct SupervisorProjectAssignmentView: View {
    @State private var project: Project
    let cohort: Cohort
    let onChanged: () async -> Void

    @State private var supervisors = [AcademicDirectoryEntry]()
    @State private var loading = true
    @State private var savingID: String?
    @State private var error: String?
    @State private var supervisorToRemoveID: String?

    private let academicService = FirebaseAcademicAccessService()
    private let projectService = FirebaseProjectService()

    init(project: Project, cohort: Cohort, onChanged: @escaping () async -> Void) {
        _project = State(initialValue: project)
        self.cohort = cohort
        self.onChanged = onChanged
    }

    var body: some View {
        WorkspacePage(title: "Project Supervisors") {
            WorkspaceSection(title: project.title) {
                Text("\(cohort.name) · \(cohort.academicYear)")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let error {
                    Text(error).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                }
            }

            WorkspaceSection(title: "Current Assignments") {
                if project.supervisorIDs.isEmpty {
                    Text("No supervisor is assigned.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    ForEach(project.supervisorIDs, id: \.self) { uid in
                        let supervisor = supervisors.first { $0.id == uid }
                        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(supervisor?.displayName ?? project.supervisorDisplayName(for: uid) ?? "Existing supervisor")
                                    .font(.headline)
                                Text(supervisor?.email ?? (cohort.isActive
                                     ? "No active participation in this cohort."
                                     : "Inactive cohort · remove this assignment to revoke project access."))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: UfuqTheme.compactSpacing)
                            Button("Remove") { supervisorToRemoveID = uid }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UfuqTheme.destructive)
                                .disabled(savingID != nil)
                                .accessibilityLabel("Remove supervisor assignment")
                        }
                        .padding(.vertical, UfuqTheme.compactSpacing)
                    }
                }
            }

            WorkspaceSection(title: "Available Supervisors") {
                if loading {
                    ProgressView("Loading active supervisors…")
                } else if supervisors.isEmpty {
                    ContentUnavailableView(
                        "No Active Supervisors",
                        systemImage: "person.crop.circle.badge.questionmark",
                        description: Text("Onboard a supervisor and activate their cohort participation before assigning them to a project.")
                    )
                } else {
                    ForEach(supervisors) { supervisor in
                        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(supervisor.displayName).font(.headline)
                                Text(supervisor.email).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: UfuqTheme.compactSpacing)
                            if project.supervisorIDs.contains(supervisor.id) {
                                Label("Assigned", systemImage: "checkmark.circle.fill")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(UfuqTheme.action)
                            } else {
                                Button(savingID == supervisor.id ? "Assigning…" : "Assign") {
                                    Task { await setAssignment(supervisor.id, assigned: true) }
                                }
                                .buttonStyle(WorkspaceActionStyle())
                                .disabled(savingID != nil || !cohort.isActive)
                            }
                        }
                        .padding(.vertical, UfuqTheme.compactSpacing)
                    }
                }
            }
        }
        .task { await loadSupervisors() }
        .refreshable {
            await loadSupervisors()
            await reloadProject()
        }
        .alert("Remove supervisor assignment?", isPresented: Binding(
            get: { supervisorToRemoveID != nil },
            set: { if !$0 { supervisorToRemoveID = nil } }
        )) {
            Button("Cancel", role: .cancel) { supervisorToRemoveID = nil }
            Button("Remove Assignment", role: .destructive) {
                guard let supervisorID = supervisorToRemoveID else { return }
                supervisorToRemoveID = nil
                Task { await setAssignment(supervisorID, assigned: false) }
            }
        } message: {
            Text("This removes the supervisor’s access to this project.")
        }
    }

    @MainActor
    private func loadSupervisors() async {
        loading = true
        error = nil
        do {
            supervisors = try await academicService.activeAcademicSupervisors(cohortID: cohort.id)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    @MainActor
    private func reloadProject() async {
        do {
            project = try await projectService.projects(cohortID: cohort.id)
                .first { $0.id == project.id } ?? project
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    private func setAssignment(_ supervisorID: String, assigned: Bool) async {
        savingID = supervisorID
        error = nil
        do {
            try await projectService.setSupervisor(supervisorID, assigned: assigned, to: project.id)
            await reloadProject()
            await onChanged()
        } catch {
            self.error = error.localizedDescription
        }
        savingID = nil
    }
}
