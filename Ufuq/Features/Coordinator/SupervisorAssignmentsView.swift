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

    @State private var selectedProject: Project?
    @State private var confirmation: SupervisorAssignmentConfirmation?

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
            if loadingCatalogue {
                ProgressView("Loading cohorts…")
            } else if let catalogueError {
                unavailable(catalogueError) { Task { await loadCatalogue() } }
            } else if cohorts.isEmpty {
                ContentUnavailableView("No Cohorts Available", systemImage: "person.3")
            } else {
                AcademicMenuField(
                    title: "Cohort", icon: "person.3", placeholder: "Select a cohort",
                    value: cohorts.first { $0.id == selectedCohortID }.map(cohortLabel),
                    selection: $selectedCohortID, options: cohorts.map { ($0.id, cohortLabel($0)) }
                )
            }

            if !loadingCatalogue, catalogueError == nil, let cohort = cohorts.first(where: { $0.id == selectedCohortID }) {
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
                        VStack(spacing: 0) {
                            ForEach(Array(projects.prefix(visibleCount))) { project in
                                if project.id != projects.first?.id { UfuqManagementDivider() }
                                Button { selectedProject = project } label: {
                                    CoordinatorProjectRow(project: project)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, UfuqTheme.contentSpacing)
                        .ufuqGlass()
                        if projects.count > 10 {
                            UfuqPaginationControl(visibleCount: $visibleCount, total: projects.count, pageSize: 10)
                        }
                    }
                }
            }
        }
        .sheet(item: $selectedProject) { project in
            if let cohort = cohorts.first(where: { $0.id == project.cohortID }) {
                CoordinatorAssignSupervisorView(project: project, cohort: cohort, projects: projects) {
                    confirmation = $0
                }
            }
        }
        .overlay {
            if let confirmation {
                SupervisorAssignmentConfirmationOverlay(confirmation: confirmation) { self.confirmation = nil }
            }
        }
        .task(id: CoordinatorRefreshCenter.shared.revision) { await loadCatalogue() }
        .onChange(of: selectedCohortID) { _, _ in
            visibleCount = 10
            projects = []
            Task { await loadProjects() }
        }
        .refreshable { await loadCatalogue() }
    }

    private func cohortLabel(_ cohort: Cohort) -> String {
        "\(cohort.name) · \(cohort.academicYear)\(cohort.isActive ? "" : " · Inactive")"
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
            if !cohorts.contains(where: { $0.id == selectedCohortID }) {
                selectedCohortID = cohorts.first?.id
            } else {
                await loadProjects()
            }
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
            let result = try await projectService.projects(cohortID: selectedCohortID)
            guard selectedCohortID == self.selectedCohortID else { return }
            projects = result
        } catch {
            guard selectedCohortID == self.selectedCohortID else { return }
            projectError = error.localizedDescription
        }
        loadingProjects = false
    }
}

struct CoordinatorProjectRow: View {
    let project: Project

    var body: some View {
        let unassigned = project.status == .active && project.supervisorIDs.isEmpty
        let tint = unassigned ? Color.orange : UfuqTheme.action
        return HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: unassigned ? "person.badge.plus" : "folder")
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title).font(.subheadline.weight(.semibold))
                Text(project.status == .active ? projectSupervisorSummary(project) : project.status.rawValue.capitalized)
                    .font(.footnote)
                    .foregroundStyle(unassigned ? tint : Color.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, UfuqTheme.contentSpacing)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }

    private func projectSupervisorSummary(_ project: Project) -> String {
        let names = project.supervisorIDs.compactMap { project.supervisorDisplayName(for: $0) }
        if !names.isEmpty && names.count == project.supervisorIDs.count { return names.joined(separator: ", ") }
        return project.supervisorIDs.isEmpty
            ? "No supervisor assigned"
            : "\(project.supervisorIDs.count) assigned supervisor\(project.supervisorIDs.count == 1 ? "" : "s")"
    }
}
