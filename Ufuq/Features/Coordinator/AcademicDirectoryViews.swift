import SwiftUI
import UfuqModels

struct AcademicDirectoryView: View {
    let role: UserRole

    enum StatusFilter: String, CaseIterable {
        case all = "All"
        case active = "Active"
        case inactive = "Inactive"
    }

    init(role: UserRole, initialStatus: StatusFilter = .all, initialCohort: Cohort? = nil) {
        self.role = role
        _selectedStatus = State(initialValue: initialStatus)
        _selectedProgrammeID = State(initialValue: initialCohort?.programmeID)
        _selectedCohortID = State(initialValue: initialCohort?.id)
    }

    @State private var showingOnboarding = false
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
    @State private var visibleCount = 5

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
            VStack(alignment: .leading, spacing: 14) {
                if loadingCatalogue {
                    UfuqLoadingView("Loading assigned cohorts…")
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
                    if !loadingEntries && directoryError == nil {
                        DirectoryAccountMetrics(total: accounts.count, active: accounts.filter(\.isActive).count)
                    }

                    Text("Directory").font(.title3.bold())
                    UfuqSearchField(title: role == .student ? "Search students" : "Search supervisors",
                                    text: $searchText)

                    AcademicFilterRow(programmes: programmes, programmeID: $selectedProgrammeID,
                                      cohorts: filteredCohorts, cohortID: $selectedCohortID)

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

                    if let directoryError {
                        unavailable("Unable to Load Directory", message: directoryError) {
                            Task { await loadEntries() }
                        }
                    } else if loadingEntries {
                        UfuqLoadingView("Loading academic accounts…")
                    } else if filteredAccounts.isEmpty {
                        ContentUnavailableView(
                            role == .student ? "No Students Found" : "No Supervisors Found",
                            systemImage: "person.2",
                            description: Text("No accounts match the current filters.")
                        )
                    } else {
                        ForEach(Array(filteredAccounts.prefix(visibleCount))) { account in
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
                        UfuqPaginationControl(visibleCount: $visibleCount, total: filteredAccounts.count, pageSize: 5)
                    }
                }
            }

            WorkspaceSection(title: "Onboarding") {
                Button {
                    showingOnboarding = true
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
        .sheet(isPresented: $showingOnboarding) {
            AcademicAccountOnboardingView(
                role: role == .student ? .student : .academicSupervisor,
                initialCohort: cohorts.first { $0.id == selectedCohortID && $0.isActive }
            )
        }
        .task(id: CoordinatorRefreshCenter.shared.revision) { await loadCatalogue() }
        .task(id: "\(selectedCohortID ?? "")-\(filteredCohorts.map(\.id).joined(separator: ","))-\(CoordinatorRefreshCenter.shared.revision)") {
            await loadEntries()
        }
        .onChange(of: selectedProgrammeID) { _, _ in
            selectedCohortID = nil
            visibleCount = 5
        }
        .onChange(of: selectedCohortID) { _, _ in visibleCount = 5 }
        .onChange(of: selectedStatus) { _, _ in visibleCount = 5 }
        .onChange(of: searchText) { _, _ in visibleCount = 5 }
        .refreshable {
            await loadCatalogue()
            await loadEntries()
        }
    }

    private func directoryAction(_ title: String, icon: String) -> some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: icon)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 36, height: 36)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.ink)
                .multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.action.opacity(0.8))
                .accessibilityHidden(true)
        }
        .padding(UfuqTheme.contentSpacing)
        .contentShape(Rectangle())
        .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.12), interactive: true)
    }

    private func directoryRow(_ account: AcademicDirectoryAccount) -> some View {
        let entry = account.entry
        return UfuqAccountDirectoryRow(name: entry.displayName, email: entry.email,
                                       status: account.isActive ? "Active" : "Inactive",
                                       isActive: account.isActive)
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

/// Resolve a progress record to the same directory account used by Student Management.
struct StudentDirectoryDestination: View {
    let studentID: String
    let cohortID: String?
    @Environment(AuthenticatedSession.self) private var session
    @State private var catalogue: AcademicAccessCatalogue?
    @State private var account: AcademicDirectoryAccount?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let account, let catalogue {
                AcademicDirectoryDetailView(account: account, cohorts: catalogue.cohorts,
                                            programmes: catalogue.programmes)
            } else {
                WorkspacePage(title: "Student Details") {
                    if failed {
                        ContentUnavailableView("Student details unavailable", systemImage: "person.crop.circle.badge.exclamationmark")
                        Button("Try again") { retry += 1 }.buttonStyle(UfuqPrimaryButtonStyle())
                    } else {
                        UfuqLoadingView("Loading student…").frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .task(id: "\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")/\(studentID)/\(cohortID ?? "")/\(retry)") {
            account = nil
            failed = false
            guard session.role == .coordinator else { failed = true; return }
            let service = FirebaseAcademicAccessService()
            do {
                let scope = try await service.catalogue(includeInactiveCohorts: true)
                let ids = scope.cohorts.map(\.id).filter { cohortID == nil || $0 == cohortID }
                guard !ids.isEmpty else { failed = true; return }
                let accounts = try await service.academicAccounts(cohortIDs: ids, role: .student)
                guard !Task.isCancelled else { return }
                catalogue = scope
                account = accounts.first { $0.id == studentID }
                failed = account == nil
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

private struct AcademicDirectoryDetailView: View {
    @Environment(\.openURL) private var openURL
    @State private var mailUnavailable = false
    let account: AcademicDirectoryAccount
    let cohorts: [Cohort]
    let programmes: [Programme]

    private var entry: AcademicDirectoryEntry { account.entry }

    private var emailURL: URL? {
        let address = entry.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }),
              !address.contains(where: { $0.isWhitespace || ",;".contains($0) }) else { return nil }
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        return components.url
    }

    var body: some View {
        WorkspacePage(title: entry.role == .student ? "Student Details" : "Supervisor Details") {
            DirectoryAccountSummary(name: entry.displayName, status: entry.accountStatus) {
                if entry.role == .student {
                    DirectoryDetailRow("Student ID", entry.universityStudentNumber ?? "Not recorded", symbol: "person.text.rectangle")
                    Divider()
                }
                DirectoryDetailRow("University email", entry.email, symbol: "envelope")
                if account.cohortEntries.count == 1, let membership = account.cohortEntries.first {
                    Divider()
                    DirectoryDetailRow("Programme", programmeName(membership), symbol: "graduationcap")
                    Divider()
                    DirectoryDetailRow("Cohort", cohortName(membership), symbol: "person.3")
                }
                if entry.role == .student, account.isActive {
                    ForEach(account.cohortEntries, id: \.cohortID) { membership in
                        Divider()
                        if account.cohortEntries.count > 1 {
                            Text(cohortName(membership)).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(spacing: UfuqTheme.contentSpacing) {
                            Image(systemName: "person.badge.shield.checkmark")
                                .font(.title2).foregroundStyle(UfuqTheme.action)
                                .frame(width: 32)
                            AcademicSupervisorRow(studentID: membership.id, cohortID: membership.cohortID,
                                                  coordinatorStudentName: membership.displayName)
                        }
                    }
                }
            }
            if entry.role == .supervisor {
                SupervisorWorkloadSection(account: account, cohorts: cohorts)
            }
            if let url = emailURL {
                Button {
                    openURL(url) { opened in
                        if !opened { mailUnavailable = true }
                    }
                } label: {
                    Label(entry.role == .student ? "Email student" : "Email supervisor", systemImage: "envelope")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                        .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.12), interactive: true)
                }
                .buttonStyle(.plain)
                .alert("Couldn’t open an email app", isPresented: $mailUnavailable) {
                    Button("Copy email address") { UIPasteboard.general.string = entry.email }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(entry.email)
                }
            }

            ForEach(account.cohortEntries, id: \.cohortID) { cohortEntry in
                let cohort = cohorts.first { $0.id == cohortEntry.cohortID }
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    if account.cohortEntries.count > 1 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cohortName(cohortEntry)).font(.headline).accessibilityAddTraits(.isHeader)
                            Text(programmeName(cohortEntry)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if entry.role == .student, let cohort {
                        NavigationLink {
                            CohortsView(initialSearchText: entry.displayName, presentation: .pushed, initialCohort: cohort)
                        } label: {
                            DirectoryActionRow(title: "View cohort progress", symbol: "chart.bar")
                        }
                        .buttonStyle(.plain)
                    }
                    CohortAccessCard(uid: cohortEntry.id, cohortID: cohortEntry.cohortID, role: cohortEntry.role,
                                     displayName: cohortEntry.displayName, cohortName: cohortName(cohortEntry))
                }
            }
        }
    }

    private func cohortName(_ membership: AcademicDirectoryEntry) -> String {
        cohorts.first { $0.id == membership.cohortID }?.name ?? membership.cohortID
    }

    private func programmeName(_ membership: AcademicDirectoryEntry) -> String {
        programmes.first { $0.id == membership.programmeID }?.name ?? membership.programmeID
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
                if active && role == .student {
                    CoordinatorStudentProfile(studentID: uid, cohortID: cohortID)
                }
                let action = active ? "Revoke cohort access" : "Restore cohort access"
                DirectoryAccessButton(active: active, saving: saving, title: action) {
                    confirmingChange = true
                }
                .alert(action + "?", isPresented: $confirmingChange) {
                    Button("Cancel", role: .cancel) {}
                    Button(active ? "Revoke access" : "Restore access", role: active ? .destructive : nil) {
                        saving = true
                        accessError = nil
                        Task {
                            defer { saving = false }
                            do {
                                let refreshed = try await FirebaseAcademicAccessService().setMembershipActive(!active, uid: uid, cohortID: cohortID, role: role)
                                membershipActive = !active
                                if !refreshed { accessError = "Access updated. Refresh Cohort to retry academic assignments." }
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
            } else if accessError == nil { UfuqLoadingView() }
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


struct AcademicFilterRow: View {
    let programmes: [Programme]
    @Binding var programmeID: String?
    var cohorts: [Cohort]? = nil
    var cohortID: Binding<String?>? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if !programmes.isEmpty {
                    Menu {
                        Picker("Programme", selection: $programmeID) {
                            Text("All programmes").tag(String?.none)
                            ForEach(programmes) { programme in
                                Text(programme.name).tag(Optional(programme.id))
                            }
                        }
                    } label: {
                        chip("Programme", value: programmes.first { $0.id == programmeID }?.name,
                             fallback: "All programmes")
                    }
                }
                if let cohorts, let cohortID {
                    Menu {
                        Picker("Cohort", selection: cohortID) {
                            Text("All cohorts").tag(String?.none)
                            ForEach(cohorts) { cohort in
                                Text("\(cohort.name) · \(cohort.academicYear)\(cohort.isActive ? "" : " · Inactive")")
                                    .tag(Optional(cohort.id))
                            }
                        }
                    } label: {
                        chip("Cohort", value: cohorts.first { $0.id == cohortID.wrappedValue }?.name,
                             fallback: "All cohorts")
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollClipDisabled()
    }

    private func chip(_ label: String, value: String?, fallback: String) -> some View {
        HStack(spacing: 6) {
            Text(value ?? fallback).lineLimit(1).frame(maxWidth: 210)
            Image(systemName: "chevron.down").font(.caption2).accessibilityHidden(true)
        }
        .font(.subheadline)
        .foregroundStyle(value == nil ? UfuqTheme.ink : UfuqTheme.action)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .glassControl(selected: value != nil)
        .accessibilityLabel("\(label), \(value ?? fallback)")
    }
}
