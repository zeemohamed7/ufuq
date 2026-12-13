import SwiftUI
import UfuqModels

struct AcademicDirectoryView: View {
    let role: UserRole

    @State private var catalogue: AcademicAccessCatalogue?
    @State private var selectedCohortID: String?
    @State private var entries = [AcademicDirectoryEntry]()
    @State private var catalogueError: String?
    @State private var directoryError: String?
    @State private var loadingCatalogue = true
    @State private var loadingEntries = false

    private let service = FirebaseAcademicAccessService()

    private var title: String {
        role == .student ? "Student Management" : "Academic Supervisor Management"
    }

    private var cohorts: [Cohort] {
        catalogue?.cohorts.sorted {
            if $0.name == $1.name { return $0.academicYear > $1.academicYear }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        } ?? []
    }

    var body: some View {
        WorkspacePage(title: title) {
            WorkspaceSection(title: role == .student ? "Student Directory" : "Academic Supervisor Directory") {
                if loadingCatalogue {
                    ProgressView("Loading assigned cohorts…")
                } else if let catalogueError {
                    unavailable("Unable to Load Cohorts", message: catalogueError) {
                        Task { await loadCatalogue() }
                    }
                } else if cohorts.isEmpty {
                    ContentUnavailableView(
                        "No Cohorts Available",
                        systemImage: "person.3",
                        description: Text("An authorized cohort is required to view academic accounts.")
                    )
                } else {
                    Picker("Cohort", selection: $selectedCohortID) {
                        Text("Select a cohort").tag(String?.none)
                        ForEach(cohorts) { cohort in
                            Text("\(cohort.name) · \(cohort.academicYear)\(cohort.isActive ? "" : " · Inactive")")
                                .tag(Optional(cohort.id))
                        }
                    }
                    .accessibilityLabel("Select cohort")

                    if let directoryError {
                        unavailable("Unable to Load Directory", message: directoryError) {
                            Task { await loadEntries() }
                        }
                    } else if loadingEntries {
                        ProgressView("Loading academic accounts…")
                    } else if selectedCohortID != nil && entries.isEmpty {
                        ContentUnavailableView(
                            role == .student ? "No Students Yet" : "No Academic Supervisors Yet",
                            systemImage: "person.2",
                            description: Text("Accounts appear after they are onboarded to this cohort.")
                        )
                    } else {
                        ForEach(entries) { entry in
                            NavigationLink {
                                AcademicDirectoryDetailView(
                                    entry: entry,
                                    cohort: cohorts.first { $0.id == entry.cohortID },
                                    programmeName: catalogue?.programmes.first {
                                        $0.id == entry.programmeID
                                    }?.name ?? entry.programmeID
                                )
                            } label: {
                                WorkspaceRow(
                                    title: entry.displayName,
                                    subtitle: "\(entry.email) · \(entry.accountStatus.rawValue.capitalized)",
                                    symbol: role == .student ? "person" : "person.crop.circle"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            WorkspaceSection(title: role == .student ? "Student Management" : "Academic Supervisor Management") {
                NavigationLink {
                    AcademicAccountOnboardingView(
                        role: role == .student ? .student : .academicSupervisor
                    )
                } label: {
                    WorkspaceRow(
                        title: role == .student ? "Bulk Student Onboarding" : "Bulk Supervisor Onboarding",
                        subtitle: "Add registry-listed accounts to an active cohort",
                        symbol: "person.badge.plus"
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .task { await loadCatalogue() }
        .onChange(of: selectedCohortID) { _, _ in
            Task { await loadEntries() }
        }
        .refreshable {
            await loadCatalogue()
            await loadEntries()
        }
    }

    private func unavailable(_ title: String, message: String, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            ContentUnavailableView(title, systemImage: "exclamationmark.triangle", description: Text(message))
            Button("Try again", action: retry).buttonStyle(WorkspaceActionStyle())
        }
    }

    @MainActor
    private func loadCatalogue() async {
        loadingCatalogue = true
        catalogueError = nil
        do {
            let loaded = try await service.catalogue(includeInactiveCohorts: true)
            catalogue = loaded
            if selectedCohortID == nil {
                selectedCohortID = cohorts.first?.id
            }
        } catch {
            catalogueError = error.localizedDescription
        }
        loadingCatalogue = false
    }

    @MainActor
    private func loadEntries() async {
        guard let selectedCohortID else {
            entries = []
            directoryError = nil
            return
        }
        loadingEntries = true
        directoryError = nil
        do {
            entries = try await service.academicDirectory(cohortID: selectedCohortID, role: role)
        } catch {
            directoryError = error.localizedDescription
        }
        loadingEntries = false
    }
}

private struct AcademicDirectoryDetailView: View {
    let entry: AcademicDirectoryEntry
    let cohort: Cohort?
    let programmeName: String

    var body: some View {
        WorkspacePage(title: entry.role == .student ? "Student Details" : "Supervisor Details") {
            WorkspaceSection(title: entry.displayName) {
                UfuqCard {
                    value("University Email", entry.email)
                    value("Role", entry.role == .student ? "Student" : "Academic Supervisor")
                    value("Account Status", entry.accountStatus.rawValue.capitalized)
                    value("Programme", programmeName)
                    value("Cohort", cohort.map { "\($0.name) · \($0.academicYear)" } ?? entry.cohortID)
                }
            }
            Text("This directory shows only the account information needed for cohort management.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func value(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(text).font(.body).textSelection(.enabled)
        }
    }
}
