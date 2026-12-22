import SwiftUI
import UfuqModels

struct ManageCohortsView: View {
    private enum Status: String, CaseIterable {
        case all = "All"
        case active = "Active"
        case inactive = "Inactive"
    }

    private struct Counts {
        let students: Int
        let supervisors: Int
    }

    @Environment(AuthenticatedSession.self) private var session
    @State private var catalogue: AcademicAccessCatalogue?
    @State private var programmeID: String?
    @State private var status: Status = .all
    @State private var search = ""
    @State private var visibleCount = 10
    @State private var counts: [String: Counts] = [:]
    @State private var unavailableCounts: Set<String> = []
    @State private var loading = true
    @State private var error: String?
    @State private var success: String?
    @State private var showingCreate = false
    @State private var requestID = UUID()

    private var scopedCohorts: [Cohort] {
        (catalogue?.cohorts ?? []).filter { programmeID == nil || $0.programmeID == programmeID }
    }

    private var filteredCohorts: [Cohort] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return scopedCohorts.filter { cohort in
            let matchesStatus = status == .all || (status == .active ? cohort.isActive : !cohort.isActive)
            let programme = programmeName(cohort.programmeID)
            return matchesStatus && (query.isEmpty || cohort.name.localizedCaseInsensitiveContains(query) ||
                cohort.academicYear.localizedCaseInsensitiveContains(query) ||
                programme.localizedCaseInsensitiveContains(query))
        }.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            if order != .orderedSame { return order == .orderedAscending }
            if $0.academicYear != $1.academicYear { return $0.academicYear > $1.academicYear }
            return $0.id < $1.id
        }
    }

    var body: some View {
        WorkspacePage(title: "Manage Cohorts") {
            UfuqDashboardKPIGrid {
                UfuqDashboardKPICard(title: "Total", symbol: "person.3",
                                     value: countValue(scopedCohorts.count), color: UfuqTheme.action)
                UfuqDashboardKPICard(title: "Active", symbol: "checkmark.circle",
                                     value: countValue(scopedCohorts.filter(\.isActive).count), color: .green)
                UfuqDashboardKPICard(title: "Inactive", symbol: "pause.circle",
                                     value: countValue(scopedCohorts.filter { !$0.isActive }.count), color: .orange)
            }

            Button { showingCreate = true } label: {
                Label("New cohort", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(loading || error != nil || !(catalogue?.programmes.contains(where: \.isActive) ?? false))

            UfuqSearchField(title: "Search cohorts", text: $search)

            Picker("Programme", selection: $programmeID) {
                Text("All programmes").tag(String?.none)
                ForEach((catalogue?.programmes ?? []).sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }) { programme in
                    Text(programme.name).tag(Optional(programme.id))
                }
            }
            .accessibilityLabel("Select programme")

            UfuqFilterBar(label: "Cohort status", selection: $status, options: Status.allCases,
                          title: { $0.rawValue }, symbol: { value in
                switch value {
                case .all: "person.3"
                case .active: "checkmark.circle"
                case .inactive: "pause.circle"
                }
            })

            if let success {
                Label(success, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(.green)
            }
            if loading {
                ProgressView("Loading cohorts…")
            } else if let error {
                ContentUnavailableView("Unable to Load Cohorts", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
                Button("Try again") { Task { await load() } }.frame(minHeight: 44)
            } else if filteredCohorts.isEmpty {
                ContentUnavailableView("No Cohorts Found", systemImage: "person.3",
                                       description: Text("No cohorts match the current filters."))
            } else {
                ForEach(Array(filteredCohorts.prefix(visibleCount))) { cohort in
                    NavigationLink {
                        CohortManagementDetailView(cohort: cohort, programmes: catalogue?.programmes ?? [])
                    } label: {
                        cohortRow(cohort)
                    }
                    .buttonStyle(.plain)
                }
                UfuqPaginationControl(visibleCount: $visibleCount, total: filteredCohorts.count, pageSize: 10)
            }
        }
        .sheet(isPresented: $showingCreate) {
            CohortFormSheet(cohort: nil, programmes: catalogue?.programmes ?? []) {
                success = "Cohort created."
                CoordinatorRefreshCenter.shared.notifyDataDidChange()
            }
        }
        .onChange(of: search) { _, _ in visibleCount = 10 }
        .onChange(of: programmeID) { _, _ in visibleCount = 10 }
        .onChange(of: status) { _, _ in visibleCount = 10 }
        .task(id: "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")-\(CoordinatorRefreshCenter.shared.revision)") {
            await load()
        }
        .refreshable { await load() }
    }

    private func countValue(_ count: Int) -> String {
        loading ? "…" : (error == nil ? String(count) : "—")
    }

    private func programmeName(_ id: String) -> String {
        catalogue?.programmes.first { $0.id == id }?.name ?? id
    }

    private func cohortRow(_ cohort: Cohort) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "person.3")
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 40, height: 40)
                .background(UfuqTheme.action.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(cohort.name).font(.subheadline.weight(.bold))
                Text("\(programmeName(cohort.programmeID)) · \(cohort.academicYear)")
                    .font(.caption).foregroundStyle(.secondary)
                if let count = counts[cohort.id] {
                    Text("\(count.students) active students · \(count.supervisors) active supervisors")
                        .font(.caption).foregroundStyle(.secondary)
                } else if unavailableCounts.contains(cohort.id) {
                    Text("Member counts unavailable").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Loading member counts…").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Text(cohort.isActive ? "Active" : "Inactive")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(cohort.isActive ? .green : .orange)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(UfuqTheme.border).frame(height: 1) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @MainActor
    private func load() async {
        let token = UUID()
        requestID = token
        loading = true
        error = nil
        counts = [:]
        unavailableCounts = []
        guard let uid = session.account?.id, session.role == .coordinator else {
            catalogue = nil
            loading = false
            error = "Sign in as a coordinator to view cohorts."
            return
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && requestID == token && session.account?.id == uid && session.role == .coordinator
        }
        let service = FirebaseAcademicAccessService()
        do {
            let loaded = try await service.catalogue(includeInactiveCohorts: true)
            guard isCurrent() else { return }
            catalogue = loaded
            loading = false
            for cohort in loaded.cohorts {
                do {
                    let students = try await service.activeMemberIDs(cohortID: cohort.id, role: .student, validateRecords: true)
                    let supervisors = try await service.activeMemberIDs(cohortID: cohort.id, role: .supervisor, validateRecords: true)
                    guard isCurrent() else { return }
                    counts[cohort.id] = Counts(students: students.count, supervisors: supervisors.count)
                } catch {
                    guard isCurrent() else { return }
                    unavailableCounts.insert(cohort.id)
                }
            }
        } catch {
            guard isCurrent() else { return }
            catalogue = nil
            loading = false
            self.error = error.localizedDescription
        }
    }
}

private struct CohortManagementDetailView: View {
    @Environment(AuthenticatedSession.self) private var session
    @State private var cohort: Cohort
    let programmes: [Programme]
    @State private var students: [AcademicDirectoryAccount] = []
    @State private var supervisors: [AcademicDirectoryAccount] = []
    @State private var projects: [Project] = []
    @State private var structure: CoordinatorStructureSnapshot?
    @State private var studentsError: String?
    @State private var supervisorsError: String?
    @State private var projectsError: String?
    @State private var structureError: String?
    @State private var error: String?
    @State private var actionError: String?
    @State private var success: String?
    @State private var loading = true
    @State private var changingStatus = false
    @State private var onboardingRole: AcademicAccountOnboardingRole?
    @State private var showingEdit = false
    @State private var confirmingStatus = false
    @State private var requestID = UUID()
    @State private var visibleStudents = 5
    @State private var visibleSupervisors = 5
    @State private var visibleProjects = 10

    init(cohort: Cohort, programmes: [Programme]) {
        _cohort = State(initialValue: cohort)
        self.programmes = programmes
    }

    private var programme: Programme? {
        programmes.first { $0.id == cohort.programmeID }
    }

    var body: some View {
        WorkspacePage(title: "Cohort Details") {
            if loading {
                ProgressView("Loading cohort…")
            } else if let error {
                ContentUnavailableView("Unable to Load Cohort", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
                Button("Try again") { Task { await load() } }.frame(minHeight: 44)
            } else {
                WorkspaceSection(title: cohort.name) {
                    UfuqCard {
                        LabeledContent("Programme", value: programme?.name ?? cohort.programmeID)
                        Divider()
                        LabeledContent("Academic year", value: cohort.academicYear)
                        Divider()
                        LabeledContent("Status", value: cohort.isActive ? "Active" : "Inactive")
                    }
                    Button("Edit cohort") { showingEdit = true }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .buttonStyle(WorkspaceActionStyle())
                    Button(cohort.isActive ? "Deactivate cohort" : "Activate cohort") {
                        confirmingStatus = true
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(changingStatus)
                    if let success {
                        Label(success, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(.green)
                    }
                    if let actionError {
                        Label(actionError, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(UfuqTheme.destructive)
                    }
                }

                WorkspaceSection(title: "Enrolled students") {
                    if let studentsError {
                        sectionError(studentsError)
                    } else if students.isEmpty {
                        Text("No students enrolled.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(students.prefix(visibleStudents))) { account in
                            UfuqAccountDirectoryRow(name: account.entry.displayName, email: account.entry.email,
                                                    status: account.isActive ? "Active" : "Inactive",
                                                    isActive: account.isActive)
                        }
                        UfuqPaginationControl(visibleCount: $visibleStudents, total: students.count, pageSize: 5)
                        NavigationLink("Manage students") {
                            AcademicDirectoryView(role: .student, initialCohort: cohort)
                        }
                    }
                    Button("Onboard students") { onboardingRole = .student }
                    .disabled(!canOnboard)
                }

                WorkspaceSection(title: "Participating supervisors") {
                    if let supervisorsError {
                        sectionError(supervisorsError)
                    } else if supervisors.isEmpty {
                        Text("No supervisors participating.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(supervisors.prefix(visibleSupervisors))) { account in
                            UfuqAccountDirectoryRow(name: account.entry.displayName, email: account.entry.email,
                                                    status: account.isActive ? "Active" : "Inactive",
                                                    isActive: account.isActive)
                        }
                        UfuqPaginationControl(visibleCount: $visibleSupervisors, total: supervisors.count, pageSize: 5)
                        NavigationLink("Manage supervisors") {
                            AcademicDirectoryView(role: .supervisor, initialCohort: cohort)
                        }
                    }
                    Button("Onboard supervisors") { onboardingRole = .academicSupervisor }
                    .disabled(!canOnboard)
                }

                WorkspaceSection(title: "Projects") {
                    if let projectsError {
                        sectionError(projectsError)
                    } else if projects.isEmpty {
                        Text("No projects in this cohort.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(projects.prefix(visibleProjects))) { project in
                            WorkspaceRow(title: project.title, subtitle: project.status.rawValue.capitalized,
                                         symbol: "folder")
                        }
                        UfuqPaginationControl(visibleCount: $visibleProjects, total: projects.count, pageSize: 10)
                    }
                    NavigationLink("View cohort progress") {
                        CohortsView(presentation: .pushed, initialCohort: cohort)
                    }
                }

                WorkspaceSection(title: "CLP structure") {
                    if let structureError {
                        sectionError(structureError)
                    } else if let published = structure?.publishedTemplate {
                        Label("Published · Version \(published.version)", systemImage: "checkmark.circle")
                    } else {
                        Label("Not published", systemImage: "doc.text")
                    }
                    if let structure {
                        let stages = structure.publishedTemplate?.stages ??
                            (structure.lastSavedAt == nil ? [] : structure.initialDraftStages)
                        if !stages.isEmpty {
                            ForEach(Array(stages.enumerated()), id: \.offset) { _, stage in
                                Text(stage.structureTitle).font(.subheadline)
                            }
                            if structure.lastSavedAt != nil {
                                Text("A saved draft is available.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink("Manage CLP structure") {
                        StructureView(presentation: .pushed, initialCohortID: cohort.id)
                    }
                }
            }
        }
        .sheet(item: $onboardingRole) { role in
            AcademicAccountOnboardingView(role: role, initialCohort: cohort)
        }
        .sheet(isPresented: $showingEdit) {
            CohortFormSheet(cohort: cohort, programmes: programmes) {
                success = "Cohort updated."
                CoordinatorRefreshCenter.shared.notifyDataDidChange()
            }
        }
        .alert(cohort.isActive ? "Deactivate cohort?" : "Activate cohort?", isPresented: $confirmingStatus) {
            Button("Cancel", role: .cancel) {}
            Button(cohort.isActive ? "Deactivate" : "Activate", role: cohort.isActive ? .destructive : nil) {
                Task { await changeStatus() }
            }
        } message: {
            Text(cohort.isActive
                 ? "New onboarding will be blocked. Existing enrolments, projects and history will be kept."
                 : "Eligible students and supervisors can be onboarded again.")
        }
        .task(id: "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")-\(CoordinatorRefreshCenter.shared.revision)") {
            await load()
        }
        .refreshable { await load() }
    }

    private var canOnboard: Bool {
        cohort.isActive && programme?.isActive == true
    }

    private func sectionError(_ message: String) -> some View {
        VStack(alignment: .leading) {
            Label(message, systemImage: "exclamationmark.triangle").font(.footnote)
            Button("Retry") { Task { await load() } }.frame(minHeight: 44)
        }
    }

    @MainActor
    private func load() async {
        let token = UUID()
        requestID = token
        loading = true
        error = nil
        studentsError = nil
        supervisorsError = nil
        projectsError = nil
        structureError = nil
        structure = nil
        guard let uid = session.account?.id, session.role == .coordinator else {
            loading = false
            error = "Sign in as a coordinator to view this cohort."
            return
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && requestID == token && session.account?.id == uid && session.role == .coordinator
        }
        let service = FirebaseAcademicAccessService()
        do {
            let current = try await service.cohort(cohortID: cohort.id)
            guard isCurrent() else { return }
            cohort = current
        } catch {
            guard isCurrent() else { return }
            self.error = "Check your cohort access and try again."
            loading = false
            return
        }
        do {
            let result = try await service.academicAccounts(cohortIDs: [cohort.id], role: .student, validateMemberships: true)
            guard isCurrent() else { return }
            students = result
        } catch {
            guard isCurrent() else { return }
            studentsError = "Students could not be loaded."
        }
        do {
            let result = try await service.academicAccounts(cohortIDs: [cohort.id], role: .supervisor, validateMemberships: true)
            guard isCurrent() else { return }
            supervisors = result
        } catch {
            guard isCurrent() else { return }
            supervisorsError = "Supervisors could not be loaded."
        }
        do {
            let result = try await FirebaseProjectService().projects(cohortID: cohort.id)
            guard isCurrent() else { return }
            projects = result
        } catch {
            guard isCurrent() else { return }
            projectsError = "Projects could not be loaded."
        }
        do {
            let result = try await CoordinatorStructureService().fetchSnapshot(uid: uid, cohortID: cohort.id)
            guard isCurrent() else { return }
            guard result.primaryCohortID == cohort.id else {
                throw FirebaseAcademicAccessService.ServiceError.notAuthorized
            }
            structure = result
        } catch {
            guard isCurrent() else { return }
            structureError = "CLP structure could not be loaded."
        }
        guard isCurrent() else { return }
        loading = false
    }

    @MainActor
    private func changeStatus() async {
        changingStatus = true
        actionError = nil
        success = nil
        defer { changingStatus = false }
        do {
            try await FirebaseAcademicAccessService().updateCohort(
                cohort, name: cohort.name, academicYear: cohort.academicYear, isActive: !cohort.isActive
            )
            success = cohort.isActive ? "Cohort deactivated." : "Cohort activated."
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
        } catch {
            actionError = "The change could not be confirmed. Refresh and check your access."
        }
    }
}

private struct CohortFormSheet: View {
    let cohort: Cohort?
    let programmes: [Programme]
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var programmeID: String?
    @State private var name: String
    @State private var year: String
    @State private var isActive: Bool
    @State private var saving = false
    @State private var error: String?
    @State private var requestID = UUID().uuidString

    init(cohort: Cohort?, programmes: [Programme], onSaved: @escaping () -> Void) {
        self.cohort = cohort
        self.programmes = programmes
        self.onSaved = onSaved
        _programmeID = State(initialValue: cohort?.programmeID)
        _name = State(initialValue: cohort?.name ?? "")
        _year = State(initialValue: cohort?.academicYear ?? "")
        _isActive = State(initialValue: cohort?.isActive ?? true)
    }

    private var canSave: Bool {
        programmeID != nil && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !year.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving
    }

    private enum Field { case name, year }
    @FocusState private var focused: Field?

    var body: some View {
        AcademicFormSheet(title: cohort == nil ? "New cohort" : "Edit cohort", busy: saving) {
            if let cohort {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Programme").font(.subheadline.bold())
                    Label(programmes.first { $0.id == cohort.programmeID }?.name ?? cohort.programmeID,
                          systemImage: "lock")
                        .foregroundStyle(.secondary)
                }
            } else {
                AcademicProgrammeField(programmes: programmes.filter(\.isActive).sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }, selection: $programmeID)
            }
            input("Cohort name", prompt: "e.g. Spring 2027", text: $name, field: .name)
            input("Academic year", prompt: "e.g. 2026–2027", text: $year, field: .year)
            if cohort == nil { Toggle("Active", isOn: $isActive) }
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
        } footer: {
            Button(saving ? "Saving…" : (cohort == nil ? "Create cohort" : "Save changes")) {
                focused = nil
                Task { await save() }
            }
            .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
            .disabled(!canSave)
        }
        .onChange(of: name) { _, _ in requestID = UUID().uuidString }
        .onChange(of: year) { _, _ in requestID = UUID().uuidString }
        .onChange(of: programmeID) { _, _ in requestID = UUID().uuidString }
        .onChange(of: isActive) { _, _ in requestID = UUID().uuidString }
    }

    private func input(_ title: String, prompt: String, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.subheadline.bold())
            TextField(prompt, text: text)
                .textFieldStyle(.plain)
                .accessibilityLabel(title)
                .focused($focused, equals: field)
                .submitLabel(field == .name ? .next : .done)
                .onSubmit { focused = field == .name ? .year : nil }
                .padding(14)
                .background(UfuqTheme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        .strokeBorder(focused == field ? UfuqTheme.action : UfuqTheme.ink.opacity(0.4),
                                      lineWidth: focused == field ? 2 : 1)
                        .allowsHitTesting(false)
                }
        }
    }

    @MainActor
    private func save() async {
        guard canSave, let programmeID else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            let service = FirebaseAcademicAccessService()
            if let cohort {
                try await service.updateCohort(cohort, name: name, academicYear: year,
                                               isActive: cohort.isActive, requestID: requestID)
            } else {
                _ = try await service.createCohort(programmeID: programmeID, name: name,
                                                   academicYear: year, isActive: isActive, requestID: requestID)
            }
            onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
