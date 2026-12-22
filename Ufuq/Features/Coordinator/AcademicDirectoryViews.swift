import SwiftUI
import UfuqModels

struct AcademicDirectoryView: View {
    let role: UserRole

    enum StatusFilter: String, CaseIterable {
        case all = "All"
        case active = "Active"
        case inactive = "Inactive"
    }

    init(role: UserRole, initialStatus: StatusFilter = .all) {
        self.role = role
        _selectedStatus = State(initialValue: initialStatus)
    }

    @State private var catalogue: AcademicAccessCatalogue?
    @State private var selectedProgrammeID: String?
    @State private var selectedCohortID: String?
    @State private var selectedStatus: StatusFilter
    @State private var accounts = [AcademicDirectoryAccount]()
    @State private var searchText = ""
    @State private var catalogueError: String?
    @State private var directoryError: String?
    @State private var loadingCatalogue = true
    @State private var loadingEntries = false
    @State private var directoryRequestID = UUID()

    private let service = FirebaseAcademicAccessService()

    private var title: String {
        role == .student ? "Student Management" : "Supervisor Management"
    }

    private var cohorts: [Cohort] {
        catalogue?.cohorts.sorted {
            if $0.name == $1.name { return $0.academicYear > $1.academicYear }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        } ?? []
    }

    private var programmes: [Programme] {
        catalogue?.programmes.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } ?? []
    }

    private var filteredCohorts: [Cohort] {
        guard let selectedProgrammeID else { return cohorts }
        return cohorts.filter { $0.programmeID == selectedProgrammeID }
    }

    private var filteredAccounts: [AcademicDirectoryAccount] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return accounts.filter { account in
            let matchesStatus = selectedStatus == .all ||
                (selectedStatus == .active ? account.isActive : !account.isActive)
            let matchesSearch = query.isEmpty ||
                account.entry.displayName.localizedCaseInsensitiveContains(query) ||
                account.entry.email.localizedCaseInsensitiveContains(query)
            return matchesStatus && matchesSearch
        }
    }

    var body: some View {
        WorkspacePage(title: title) {
            WorkspaceSection(title: role == .student ? "Students" : "Academic supervisors") {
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
                    if !programmes.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "graduationcap")
                                .foregroundStyle(UfuqTheme.action)
                            Picker("Programme", selection: $selectedProgrammeID) {
                                Text("All programmes").tag(String?.none)
                                ForEach(programmes) { programme in
                                    Text(programme.name).tag(Optional(programme.id))
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("Select programme")
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "person.3")
                            .foregroundStyle(UfuqTheme.action)
                        Picker("Cohort", selection: $selectedCohortID) {
                            Text("All cohorts").tag(String?.none)
                            ForEach(filteredCohorts) { cohort in
                                Text("\(cohort.name)\(cohort.isActive ? "" : " · Inactive")")
                                    .tag(Optional(cohort.id))
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Select cohort")

                    TextField(role == .student ? "Search students" : "Search supervisors", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search directory")

                    UfuqFilterBar(
                        label: "Account status", selection: $selectedStatus, options: StatusFilter.allCases,
                        title: { $0.rawValue }, symbol: { status in
                            switch status {
                            case .all: "person.2"
                            case .active: "checkmark.circle"
                            case .inactive: "pause.circle"
                            }
                        }
                    )

                    if !loadingEntries && directoryError == nil {
                        HStack(spacing: UfuqTheme.compactSpacing) {
                            directoryStat(title: role == .student ? "Students" : "Supervisors", value: accounts.count)
                            directoryStat(title: "Active", value: accounts.filter(\.isActive).count)
                        }
                    }

                    if let directoryError {
                        unavailable("Unable to Load Directory", message: directoryError) {
                            Task { await loadEntries() }
                        }
                    } else if loadingEntries {
                        ProgressView("Loading academic accounts…")
                    } else if filteredAccounts.isEmpty {
                        ContentUnavailableView(
                            role == .student ? "No Students Found" : "No Supervisors Found",
                            systemImage: "person.2",
                            description: Text("No accounts match the current filters.")
                        )
                    } else {
                        HStack {
                            Text("Directory")
                                .font(.title3.bold())
                            Spacer()
                            Text("Showing \(filteredAccounts.count) of \(accounts.count)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        ForEach(filteredAccounts) { account in
                            NavigationLink {
                                AcademicDirectoryDetailView(
                                    account: account,
                                    cohorts: cohorts,
                                    programmes: programmes
                                )
                            } label: {
                                directoryRow(account)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            WorkspaceSection(title: "Onboarding") {
                NavigationLink {
                    AcademicAccountOnboardingView(
                        role: role == .student ? .student : .academicSupervisor
                    )
                } label: {
                    directoryAction(
                        role == .student ? "Bulk Student Onboarding" : "Bulk Supervisor Onboarding",
                        icon: "person.badge.plus"
                    )
                }
                .buttonStyle(.plain)
                if role == .supervisor {
                    NavigationLink {
                        SupervisorAssignmentsView()
                    } label: {
                        directoryAction("Manage Project Assignments", icon: "folder.badge.person.crop")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task { await loadCatalogue() }
        .task(id: "\(selectedCohortID ?? "")-\(filteredCohorts.map(\.id).joined(separator: ","))-\(CoordinatorRefreshCenter.shared.revision)") {
            await loadEntries()
        }
        .onChange(of: selectedProgrammeID) { _, _ in
            selectedCohortID = nil
        }
        .refreshable {
            await loadCatalogue()
            await loadEntries()
        }
    }

    private func directoryAction(_ title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.indigo.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
            Text(title)
                .font(.subheadline.weight(.bold))
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(
            LinearGradient(colors: [Color.indigo.opacity(0.85), Color.blue.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    private func directoryStat(title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.86))
                Spacer()
                Image(systemName: title == "Active" ? "checkmark.circle" : "chart.bar")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(title == "Active" ? .green : UfuqTheme.action)
            }
            Text("\(value)")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(title == "Active" ? Color.green : Color(red: 0.72, green: 0.60, blue: 1))
            Text(title == "Active" ? "With active access" : "In selected scope")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
        .padding(12)
        .background(
            LinearGradient(
                colors: title == "Active"
                    ? [Color(red: 0.05, green: 0.16, blue: 0.16), Color(red: 0.04, green: 0.10, blue: 0.15)]
                    : [Color(red: 0.16, green: 0.10, blue: 0.42), Color(red: 0.08, green: 0.12, blue: 0.28)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ), in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(UfuqTheme.border, lineWidth: 1)
        }
    }

    private func directoryRow(_ account: AcademicDirectoryAccount) -> some View {
        let entry = account.entry
        return HStack(spacing: 12) {
            Text(initials(for: entry.displayName))
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.indigo.opacity(0.55), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.displayName)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                Text(entry.email)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
            Label(account.isActive ? "Active" : "Inactive", systemImage: "circle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(account.isActive ? .green : .orange)
                .labelStyle(.titleOnly)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func initials(for name: String) -> String {
        name.split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
            .map(String.init)
            .joined()
            .uppercased()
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
        } catch {
            catalogueError = error.localizedDescription
        }
        loadingCatalogue = false
    }

    @MainActor
    private func loadEntries() async {
        let requestID = UUID()
        directoryRequestID = requestID
        accounts = []
        let selected = selectedCohortID
        let cohortIDs = selected.map { [$0] } ?? filteredCohorts.map(\.id)
        guard !cohortIDs.isEmpty else {
            directoryError = nil
            loadingEntries = false
            return
        }
        loadingEntries = true
        directoryError = nil
        defer { if directoryRequestID == requestID { loadingEntries = false } }
        do {
            let loaded = try await service.academicAccounts(cohortIDs: cohortIDs, role: role)
            guard !Task.isCancelled, directoryRequestID == requestID,
                  self.selectedCohortID == selected else { return }
            accounts = loaded
        } catch {
            guard !Task.isCancelled, directoryRequestID == requestID,
                  self.selectedCohortID == selected else { return }
            directoryError = error.localizedDescription
        }
    }
}

private struct AcademicDirectoryDetailView: View {
    let account: AcademicDirectoryAccount
    let cohorts: [Cohort]
    let programmes: [Programme]

    private var entry: AcademicDirectoryEntry { account.entry }
    private var cohort: Cohort? { cohorts.first { $0.id == entry.cohortID } }
    private var programmeName: String {
        if Set(account.cohortEntries.map(\.programmeID)).count > 1 { return "Multiple programmes" }
        return programmes.first { $0.id == entry.programmeID }?.name ?? entry.programmeID
    }

    var body: some View {
        WorkspacePage(title: entry.role == .student ? "Student Details" : "Supervisor Details") {
            if entry.role == .supervisor || entry.role == .student {
                VStack(spacing: 8) {
                    Text(initials)
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Color.indigo.opacity(0.5), in: Circle())
                    Text(entry.displayName)
                        .font(.title2.bold())
                    Text(entry.role == .student ? "\(programmeName)" : "Academic Supervisor")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Label("Account " + entry.accountStatus.rawValue, systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(entry.accountStatus == .active ? .green : .orange)
                    if entry.role == .supervisor,
                       let url = URL(string: "mailto:\(entry.email)") {
                        Link(destination: url) {
                            Label("Email supervisor", systemImage: "envelope")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 18)
                                .frame(minHeight: 44)
                                .background(Color(red: 0.70, green: 0.55, blue: 1), in: Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(
                    LinearGradient(
                        colors: entry.role == .student
                            ? [Color(red: 0.06, green: 0.09, blue: 0.17), Color(red: 0.07, green: 0.10, blue: 0.20)]
                            : [Color.indigo.opacity(0.7), Color.purple.opacity(0.25)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ), in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
            }
            WorkspaceSection(title: entry.displayName) {
                UfuqCard {
                    if entry.role == .student {
                        detailRow("Student ID", entry.universityStudentNumber ?? "Not recorded", symbol: "person.text.rectangle", tint: .indigo)
                        Divider()
                    }
                    detailRow("University email", entry.email, symbol: "envelope", tint: .teal)
                    Divider()
                    detailRow("Programme", programmeName, symbol: "graduationcap", tint: .purple)
                    Divider()
                    detailRow("Cohort", account.cohortEntries.count > 1 ? "Multiple cohorts" : cohort?.name ?? entry.cohortID,
                              symbol: "person.3", tint: .indigo)
                    Divider()
                    detailRow("Account status", entry.accountStatus.rawValue.capitalized, symbol: "checkmark.circle", tint: entry.accountStatus == .active ? .green : .orange)
                }
            }

            ForEach(account.cohortEntries, id: \.cohortID) { cohortEntry in
                let cohortName = cohorts.first { $0.id == cohortEntry.cohortID }?.name ?? "Cohort \(cohortEntry.cohortID)"
                let programme = programmes.first { $0.id == cohortEntry.programmeID }?.name ?? cohortEntry.programmeID
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    if account.cohortEntries.count > 1 {
                        Text("\(programme) · \(cohortName)")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                    }
                    CohortAccessCard(uid: cohortEntry.id, cohortID: cohortEntry.cohortID, role: cohortEntry.role,
                                     displayName: cohortEntry.displayName, cohortName: cohortName)
                }
            }

            if entry.role == .student {
                UfuqCard {
                    Text("Project progress")
                        .font(.headline)
                    Text("Open the Cohort page to review this student’s project, supervisor and milestone progress.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func detailRow(_ label: String, _ text: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(text).font(.body.weight(.medium)).textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
    }

    private var initials: String {
        entry.displayName.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
    }
}

struct CohortAccessCard: View {
    let uid: String
    let cohortID: String
    let role: UserRole
    let displayName: String
    let cohortName: String
    @State private var membershipActive: Bool?
    @State private var confirmingChange = false
    @State private var accessError: String?
    @State private var saving = false

    var body: some View {
        VStack(spacing: 8) {
            if let active = membershipActive {
                let action = active ? "Revoke cohort access" : "Restore cohort access"
                let progress = active ? "Revoking…" : "Restoring…"
                Button {
                    confirmingChange = true
                } label: {
                    Label(saving ? progress : action,
                          systemImage: active ? "exclamationmark.triangle.fill" : "arrow.counterclockwise")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(active ? Color.white : Color.black)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(active ? Color(red: 0.77, green: 0.12, blue: 0.18) : Color(red: 0.70, green: 0.61, blue: 1),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(saving)
                .alert(action + "?", isPresented: $confirmingChange) {
                    Button("Cancel", role: .cancel) {}
                    Button(active ? "Revoke access" : "Restore access", role: active ? .destructive : nil) {
                        saving = true
                        accessError = nil
                        Task {
                            defer { saving = false }
                            do {
                                try await FirebaseAcademicAccessService().setMembershipActive(!active, uid: uid, cohortID: cohortID, role: role)
                                membershipActive = !active
                                CoordinatorRefreshCenter.shared.notifyDataDidChange()
                            } catch {
                                accessError = active ? "Could not revoke access. Please refresh and try again."
                                    : "Could not restore access. Check the account, registry, active cohort and your permissions."
                            }
                        }
                    }
                } message: {
                    Text(active
                         ? "\(displayName) will lose access to \(cohortName) and its projects immediately. Their account and assignment history will be kept."
                         : "\(displayName) will regain access to \(cohortName), including any projects still assigned to them.")
                }
            } else if accessError == nil { ProgressView() }
            if let accessError { Text(accessError).foregroundStyle(.secondary) }
        }
        .task(id: "\(uid)_\(cohortID)") {
            membershipActive = nil
            accessError = nil
            do { membershipActive = try await FirebaseAcademicAccessService().hasActiveMembership(uid: uid, cohortID: cohortID, role: role) }
            catch { accessError = "Could not verify cohort access." }
        }
    }
}
