import SwiftUI
import UfuqModels

struct CoordinatorView: View {
    @State private var catalogue: AcademicAccessCatalogue?
    @State private var selectedCohortID: String?
    @State private var summary: CoordinatorOverviewSummary?
    @State private var catalogueError: String?
    @State private var summaryError: String?
    @State private var loadingCatalogue = true
    @State private var loadingSummary = false

    private let academicService = FirebaseAcademicAccessService()
    private let partnerService = FirebasePartnerRegistrationService()
    private let projectService = FirebaseProjectService()

    private var activeCohorts: [Cohort] {
        (catalogue?.cohorts ?? []).filter(\.isActive).sorted {
            if $0.academicYear == $1.academicYear {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return $0.academicYear > $1.academicYear
        }
    }

    private var selectedCohort: Cohort? {
        activeCohorts.first { $0.id == selectedCohortID }
    }

    var body: some View {
        WorkspacePage(title: "") {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Overview")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)

                if activeCohorts.count > 1 {
                    Picker("Active Cohort", selection: $selectedCohortID) {
                        ForEach(activeCohorts) { cohort in
                            Text("\(cohort.name) · \(cohort.academicYear)")
                                .tag(Optional(cohort.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityLabel("Select active cohort")
                } else if let selectedCohort {
                    Text("\(selectedCohort.name) · \(selectedCohort.academicYear) · Active")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Academic activity across your assigned cohorts")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if loadingCatalogue {
                ProgressView("Loading assigned cohorts…")
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let catalogueError {
                unavailable("Unable to Load Overview", message: catalogueError) {
                    Task { await loadCatalogue() }
                }
            } else if activeCohorts.isEmpty {
                ContentUnavailableView(
                    "No Active Cohorts",
                    systemImage: "person.3",
                    description: Text("Create or activate a cohort to see academic activity.")
                )
            } else if selectedCohort != nil {
                if loadingSummary {
                    ProgressView("Loading cohort activity…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let summaryError {
                    unavailable("Unable to Load Cohort Activity", message: summaryError) {
                        if let selectedCohortID {
                            Task { await loadSummary(for: selectedCohortID) }
                        }
                    }
                } else if let summary {
                    metricCards(summary)
                    attentionSection(summary)
                }
            }

            WorkspaceSection(title: "Manage") {
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    spacing: UfuqTheme.contentSpacing
                ) {
                    managementLink(
                        "Students",
                        subtitle: "Directory and onboarding",
                        symbol: "person.2",
                        destination: AcademicDirectoryView(role: .student)
                    )
                    managementLink(
                        "Supervisors",
                        subtitle: "Directory and onboarding",
                        symbol: "person.2.badge.gearshape",
                        destination: AcademicDirectoryView(role: .supervisor)
                    )
                    managementLink(
                        "Assignments",
                        subtitle: "Manage project supervisors",
                        symbol: "person.2.arrow.trianglehead.counterclockwise",
                        destination: SupervisorAssignmentsView()
                    )
                    managementLink(
                        "Partners",
                        subtitle: "Review registrations",
                        symbol: "building.2.crop.circle",
                        destination: PartnerRegistrationReviewsView()
                    )
                }
            }
        }
        .task { await loadCatalogue() }
        .task(id: selectedCohortID) {
            guard let selectedCohortID else { return }
            await loadSummary(for: selectedCohortID)
        }
        .refreshable {
            await loadCatalogue()
            if let selectedCohortID {
                await loadSummary(for: selectedCohortID)
            }
        }
    }

    private func metricCards(_ summary: CoordinatorOverviewSummary) -> some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            OverviewMetricCard(value: summary.students, label: "Students", symbol: "person.2")
            OverviewMetricCard(value: summary.supervisors, label: "Supervisors", symbol: "person.2.badge.gearshape")
            OverviewMetricCard(value: summary.pendingPartners, label: "Pending Partners", symbol: "building.2")
        }
    }

    private func attentionSection(_ summary: CoordinatorOverviewSummary) -> some View {
        WorkspaceSection(title: "Needs Attention") {
            VStack(spacing: 0) {
                if summary.pendingPartners > 0 {
                    NavigationLink {
                        PartnerRegistrationReviewsView()
                    } label: {
                        OverviewAttentionRow(
                            title: "Partner Registrations",
                            subtitle: "Awaiting review",
                            count: summary.pendingPartners,
                            symbol: "building.2.crop.circle"
                        )
                    }
                    .buttonStyle(.plain)
                }

                if summary.pendingPartners > 0 && summary.projectsWithoutSupervisor > 0 {
                    Divider().overlay(UfuqTheme.border)
                }

                if summary.projectsWithoutSupervisor > 0 {
                    NavigationLink {
                        SupervisorAssignmentsView()
                    } label: {
                        OverviewAttentionRow(
                            title: "Projects Without Supervisors",
                            subtitle: "Active projects need an assignment",
                            count: summary.projectsWithoutSupervisor,
                            symbol: "person.2.arrow.trianglehead.counterclockwise"
                        )
                    }
                    .buttonStyle(.plain)
                }

                if summary.pendingPartners == 0 && summary.projectsWithoutSupervisor == 0 {
                    Label("Nothing needs your attention right now", systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, UfuqTheme.contentSpacing)
                }
            }
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
            }
        }
    }

    private func managementLink<Destination: View>(
        _ title: String,
        subtitle: String,
        symbol: String,
        destination: Destination
    ) -> some View {
        NavigationLink {
            destination
        } label: {
            ManagementTile(title: title, subtitle: subtitle, symbol: symbol)
        }
        .buttonStyle(.plain)
    }

    private func unavailable(_ title: String, message: String, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            ContentUnavailableView(title, systemImage: "exclamationmark.triangle", description: Text(message))
            Button("Try Again", action: retry)
                .buttonStyle(WorkspaceActionStyle())
        }
    }

    @MainActor
    private func loadCatalogue() async {
        loadingCatalogue = true
        catalogueError = nil
        do {
            let loaded = try await academicService.catalogue()
            catalogue = loaded
            if !loaded.cohorts.contains(where: { $0.id == selectedCohortID && $0.isActive }) {
                selectedCohortID = loaded.cohorts
                    .filter(\.isActive)
                    .sorted { $0.academicYear > $1.academicYear }
                    .first?.id
            }
        } catch {
            catalogueError = error.localizedDescription
        }
        loadingCatalogue = false
    }

    @MainActor
    private func loadSummary(for cohortID: String) async {
        loadingSummary = true
        summaryError = nil
        summary = nil
        do {
            let students = try await academicService.academicDirectory(cohortID: cohortID, role: .student)
                .filter { $0.accountStatus == .active }
            let supervisors = try await academicService.academicDirectory(cohortID: cohortID, role: .supervisor)
                .filter { $0.accountStatus == .active }
            let pendingPartners = try await partnerService.pendingRequests()
            let projectsWithoutSupervisor = try await projectService.projects(cohortID: cohortID)
                .filter { $0.status == .active && $0.supervisorIDs.isEmpty }

            guard selectedCohortID == cohortID else { return }
            summary = CoordinatorOverviewSummary(
                students: students.count,
                supervisors: supervisors.count,
                pendingPartners: pendingPartners.count,
                projectsWithoutSupervisor: projectsWithoutSupervisor.count
            )
        } catch {
            guard selectedCohortID == cohortID else { return }
            summaryError = error.localizedDescription
        }
        guard selectedCohortID == cohortID else { return }
        loadingSummary = false
    }
}

private struct CoordinatorOverviewSummary {
    let students: Int
    let supervisors: Int
    let pendingPartners: Int
    let projectsWithoutSupervisor: Int
}

private struct OverviewMetricCard: View {
    let value: Int
    let label: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .accessibilityHidden(true)
            Text(value.formatted())
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .accessibilityHidden(true)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
        .padding(12)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}

private struct OverviewAttentionRow: View {
    let title: String
    let subtitle: String
    let count: Int
    let symbol: String

    var body: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: UfuqTheme.compactSpacing)
            Text(count.formatted())
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(UfuqTheme.action)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.vertical, UfuqTheme.compactSpacing)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ManagementTile: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 42, height: 42)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Image(systemName: "arrow.up.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 142, alignment: .leading)
        .padding(UfuqTheme.contentSpacing)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}
