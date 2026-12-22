import SwiftUI
import UfuqModels

enum AcademicAccountOnboardingRole: Equatable {
    case student
    case academicSupervisor

    var serviceRole: UserRole {
        switch self {
        case .student: .student
        case .academicSupervisor: .supervisor
        }
    }

    var title: String {
        switch self {
        case .student: "Student Management"
        case .academicSupervisor: "Supervisor Management"
        }
    }

    var accountName: String {
        switch self {
        case .student: "student"
        case .academicSupervisor: "supervisor"
        }
    }

    var accountNamePlural: String {
        switch self {
        case .student: "students"
        case .academicSupervisor: "supervisors"
        }
    }
}

struct AcademicAccountOnboardingView: View {
    private let role: AcademicAccountOnboardingRole
    private let maximumBatchSize = 50

    @Environment(AuthenticatedSession.self) private var authentication
    @FocusState private var emailFieldFocused: Bool
    @State private var catalogue: AcademicAccessCatalogue?
    @State private var catalogueError: String?
    @State private var operationError: String?
    @State private var validationIssues = [String: String]()
    @State private var emailText = ""
    @State private var selectedProgrammeID: String?
    @State private var selectedCohortID: String?
    @State private var results = [FirebaseAcademicAccessService.Result]()
    @State private var pendingEmails = [String]()
    @State private var pendingCohortID: String?
    @State private var pendingRetry = false
    @State private var isLoadingCatalogue = true
    @State private var isProvisioning = false
    @State private var isValidating = false
    @State private var isReviewing = false
    @State private var showingConfirmation = false

    init(role: AcademicAccountOnboardingRole) {
        self.role = role
    }

    private var emailReview: BulkEmailReview {
        BulkEmailReview(text: emailText)
    }

    private var programmes: [Programme] {
        (catalogue?.programmes ?? []).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private var availableCohorts: [Cohort] {
        let cohorts = catalogue?.cohorts ?? []
        guard let selectedProgrammeID else { return [] }
        let filtered = cohorts.filter { $0.programmeID == selectedProgrammeID }
        return filtered.sorted {
            if $0.name == $1.name {
                return $0.academicYear < $1.academicYear
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private var selectedCohort: Cohort? {
        guard let selectedCohortID else { return nil }
        return availableCohorts.first { $0.id == selectedCohortID }
    }

    private var failedResults: [FirebaseAcademicAccessService.Result] {
        results.filter { $0.status == "failed" }
    }

    private var eligibleEmails: [String] {
        emailReview.emails.filter { validationIssues[$0] == nil }
    }

    private var canReview: Bool {
        authentication.role == .coordinator && !isLoadingCatalogue && !isProvisioning && !isValidating &&
            selectedCohort != nil && !emailReview.emails.isEmpty &&
            emailReview.emails.count <= maximumBatchSize
    }

    var body: some View {
        WorkspacePage(title: role.title) {
            WorkspaceSection(title: "Cohort") {
                cohortSelection
            }

            if isReviewing {
                reviewSection
            } else {
                emailEntrySection
            }

            if let operationError {
                errorMessage(operationError)
            }

            if !results.isEmpty {
                resultsSection
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .scrollDismissesKeyboard(.interactively)
        .tint(UfuqTheme.action)
        .task { await loadCatalogue() }
        .onChange(of: emailText) { _, _ in
            isReviewing = false
            clearResults()
        }
        .onChange(of: selectedProgrammeID) { _, _ in
            selectedCohortID = nil
            isReviewing = false
            clearResults()
        }
        .onChange(of: selectedCohortID) { _, _ in
            isReviewing = false
            clearResults()
        }
        .alert("Confirm access", isPresented: $showingConfirmation) {
            Button("Cancel", role: .cancel) {
                pendingEmails = []
                pendingCohortID = nil
            }
            Button(pendingRetry ? "Retry failed" : "Onboard accounts") {
                Task { await provisionPendingEmails() }
            }
        } message: {
            Text(confirmationMessage)
        }
    }

    @ViewBuilder
    private var cohortSelection: some View {
        if isLoadingCatalogue {
            ProgressView("Loading assigned programmes and cohorts…")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
        } else if let catalogueError {
            VStack(alignment: .leading, spacing: 12) {
                errorMessage(catalogueError)
                Button("Try again") { Task { await loadCatalogue() } }
                    .buttonStyle(WorkspaceActionStyle())
                    .disabled(isProvisioning)
            }
        } else if programmes.isEmpty {
            Label("No active programmes are assigned to your coordinator access.",
                  systemImage: "exclamationmark.circle")
                .font(.subheadline).foregroundStyle(.secondary)
        } else {
            pickerField(title: "Programme", selection: $selectedProgrammeID) {
                Text("Select a programme").tag(String?.none)
                ForEach(programmes) { programme in
                    Text(programme.name).tag(Optional(programme.id))
                }
            }
            pickerField(title: "Cohort", selection: $selectedCohortID) {
                Text("Select a cohort").tag(String?.none)
                ForEach(availableCohorts) { cohort in
                    Text("\(cohort.name) · \(cohort.academicYear)")
                        .tag(Optional(cohort.id))
                }
            }
            .disabled(selectedProgrammeID == nil || availableCohorts.isEmpty)
            if selectedProgrammeID != nil && availableCohorts.isEmpty {
                Label("No active cohorts are assigned for this programme.",
                      systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var emailEntrySection: some View {
        WorkspaceSection(title: "Email Addresses") {
            Text("Paste university emails separated by new lines, commas or semicolons. Ufuq will check each address against the university registry.")
                .font(.subheadline).foregroundStyle(.secondary)
            TextField("Email addresses", text: $emailText, axis: .vertical)
                .lineLimit(5...9)
                .focused($emailFieldFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(14)
                .frame(minHeight: 128, alignment: .topLeading)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        .stroke(UfuqTheme.border, lineWidth: 1)
                }
                .accessibilityLabel("University email addresses")
            Label("\(emailReview.detectedCount) detected · \(emailReview.emails.count) valid and unique",
                  systemImage: "envelope")
                .font(.footnote).foregroundStyle(.secondary)
            if !emailReview.invalidEmails.isEmpty || !emailReview.duplicateEmails.isEmpty {
                HStack(spacing: UfuqTheme.spacing) {
                    if !emailReview.invalidEmails.isEmpty {
                        Label("\(emailReview.invalidEmails.count) invalid", systemImage: "exclamationmark.circle")
                            .foregroundStyle(UfuqTheme.destructive)
                    }
                    if !emailReview.duplicateEmails.isEmpty {
                        Label("\(emailReview.duplicateEmails.count) duplicate", systemImage: "plus.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.footnote)
            }
            if emailReview.emails.count > maximumBatchSize {
                errorMessage("Grant access to up to \(maximumBatchSize) unique email addresses at a time.")
            }
        }
        .disabled(isProvisioning)
    }

    private var reviewSection: some View {
        WorkspaceSection(title: "Review \(eligibleEmails.count) eligible \(role.accountNamePlural)") {
            if let selectedCohort {
                Label(cohortTitle(selectedCohort), systemImage: "person.3")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(emailReview.emails, id: \.self) { email in
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        Image(systemName: validationIssues[email] == nil
                              ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(validationIssues[email] == nil
                                             ? UfuqTheme.action : UfuqTheme.destructive)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(email).font(.subheadline).textSelection(.enabled)
                            if let issue = validationIssues[email] {
                                Text(issue).font(.footnote).foregroundStyle(UfuqTheme.destructive)
                            } else {
                                Text("Verified in the university registry")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            issueDisclosure("Invalid addresses", symbol: "exclamationmark.circle",
                            addresses: emailReview.invalidEmails)
            issueDisclosure("Duplicate addresses", symbol: "plus.circle",
                            addresses: emailReview.duplicateEmails)
            if !emailReview.invalidEmails.isEmpty || !emailReview.duplicateEmails.isEmpty {
                Text("Invalid and duplicate entries will be skipped.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var resultsSection: some View {
        WorkspaceSection(title: "Access Results") {
            ForEach(results, id: \.email) { result in
                resultRow(result)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if isReviewing {
                if results.isEmpty {
                    Button(isProvisioning ? "Onboarding…" : "Confirm & onboard \(eligibleEmails.count)") {
                        requestProvisioning(eligibleEmails, retry: false)
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .disabled(isProvisioning || selectedCohort == nil ||
                              eligibleEmails.isEmpty || emailReview.emails.count > maximumBatchSize)
                    Button("Edit emails or cohort") { returnToEditing() }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(isProvisioning)
                } else {
                    if !failedResults.isEmpty {
                        Button(isProvisioning ? "Retrying…" : "Retry \(failedResults.count) failed") {
                            requestProvisioning(failedResults.map(\.email), retry: true)
                        }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                        .disabled(isProvisioning)
                    } else {
                        Button("Start another batch") { startAnotherBatch() }
                            .buttonStyle(UfuqPrimaryButtonStyle())
                            .disabled(isProvisioning)
                    }
                    Button("Edit this batch") { returnToEditing() }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(isProvisioning)
                }
            } else {
                Button(isValidating ? "Checking university registry…" : "Review \(emailReview.emails.count) addresses →") {
                    Task { await reviewAddresses() }
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
                .disabled(!canReview)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(UfuqTheme.background)
        .overlay(alignment: .top) { Divider() }
    }

    private var confirmationMessage: String {
        let cohortName = catalogue?.cohorts.first { $0.id == pendingCohortID }?.name ?? "the selected cohort"
        if role == .student {
            let action = pendingRetry ? "Retry enrolment for" : "Enrol"
            let count = pendingEmails.count
            return "\(action) \(count) \(count == 1 ? "student" : "students") in \(cohortName)? An unenrolled student’s profile cohort will be updated to match. Existing enrolments won’t be moved."
        }
        if pendingRetry {
            return "Retry access for \(pendingEmails.count) failed \(role.accountNamePlural) in \(cohortName)."
        }
        return "Create or activate Ufuq access for \(pendingEmails.count) \(role.accountNamePlural) in \(cohortName). Addresses that did not match the university registry will be skipped."
    }

    private func pickerField<SelectionValue: Hashable, Content: View>(
        title: String,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.subheadline.weight(.semibold))
            Picker(title, selection: selection, content: content)
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.horizontal, 12)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        .stroke(UfuqTheme.border, lineWidth: 1)
                }
        }
    }

    @ViewBuilder
    private func issueDisclosure(_ title: String, symbol: String, addresses: [String]) -> some View {
        if !addresses.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(addresses.indices, id: \.self) { index in
                        Text(addresses[index].isEmpty ? "Blank address" : addresses[index])
                            .font(.footnote).textSelection(.enabled)
                    }
                }
                .padding(.top, 8)
            } label: {
                Label("\(title) (\(addresses.count))", systemImage: symbol)
                    .font(.subheadline.weight(.semibold))
            }
            .tint(UfuqTheme.action)
        }
    }

    private func resultRow(_ result: FirebaseAcademicAccessService.Result) -> some View {
        let failed = result.status == "failed"
        return HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: failed ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(failed ? UfuqTheme.destructive : UfuqTheme.action)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(result.email).font(.subheadline.weight(.medium)).textSelection(.enabled)
                Text(result.message ?? resultStatus(result.status))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func resultStatus(_ status: String) -> String {
        switch status {
        case "access_granted": "Access granted"
        case "already_active": "Already active"
        case "failed": "Access not granted"
        default: status.capitalized
        }
    }

    private func cohortTitle(_ cohort: Cohort) -> String {
        let programme = catalogue?.programmes.first { $0.id == cohort.programmeID }?.name
        return [cohort.name, cohort.academicYear, programme].compactMap { $0 }.joined(separator: " · ")
    }

    private func errorMessage(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }

    @MainActor
    private func loadCatalogue() async {
        guard authentication.role == .coordinator else {
            catalogueError = "Coordinator access is required."
            isLoadingCatalogue = false
            return
        }
        isLoadingCatalogue = true
        catalogueError = nil
        defer { isLoadingCatalogue = false }
        do {
            catalogue = try await FirebaseAcademicAccessService().catalogue()
        } catch {
            catalogueError = error.localizedDescription
        }
    }

    private func requestProvisioning(_ emails: [String], retry: Bool) {
        guard let selectedCohort, !emails.isEmpty, !isProvisioning else { return }
        pendingEmails = emails
        pendingCohortID = selectedCohort.id
        pendingRetry = retry
        showingConfirmation = true
    }

    @MainActor
    private func provisionPendingEmails() async {
        guard authentication.role == .coordinator,
              let cohortID = pendingCohortID, !pendingEmails.isEmpty else {
            operationError = "Coordinator access or a cohort selection is no longer available."
            return
        }
        let emails = pendingEmails
        let retry = pendingRetry
        pendingEmails = []
        pendingCohortID = nil
        isProvisioning = true
        operationError = nil
        defer { isProvisioning = false }
        do {
            let updated = try await FirebaseAcademicAccessService().grantAccess(
                role: role.serviceRole,
                cohortID: cohortID,
                emails: emails
            )
            if updated.contains(where: { $0.status == "access_granted" }) {
                CoordinatorRefreshCenter.shared.notifyDataDidChange()
            }
            if retry {
                for result in updated {
                    if let index = results.firstIndex(where: { $0.email == result.email }) {
                        results[index] = result
                    } else {
                        results.append(result)
                    }
                }
            } else {
                results = updated
            }
        } catch {
            operationError = error.localizedDescription
        }
    }

    private func clearResults() {
        results = []
        validationIssues = [:]
        operationError = nil
    }

    @MainActor
    private func reviewAddresses() async {
        guard canReview, let selectedCohort else { return }
        emailFieldFocused = false
        isValidating = true
        operationError = nil
        defer { isValidating = false }
        do {
            validationIssues = try await FirebaseAcademicAccessService().reviewEmails(
                emailReview.emails,
                role: role.serviceRole,
                cohortID: selectedCohort.id
            )
            isReviewing = true
        } catch {
            operationError = error.localizedDescription
        }
    }

    private func returnToEditing() {
        guard !isProvisioning else { return }
        isReviewing = false
        clearResults()
    }

    private func startAnotherBatch() {
        guard !isProvisioning else { return }
        emailText = ""
        isReviewing = false
        clearResults()
    }
}
