import FirebaseFirestore
import SwiftUI
import UfuqModels

struct PartnerDirectoryView: View {
    enum Filter: String, CaseIterable {
        case partners = "Partners"
        case pending = "Pending requests"
        case rejected = "Rejected"

        var symbol: String {
            switch self {
            case .partners: "building.2"
            case .pending: "clock"
            case .rejected: "xmark.circle"
            }
        }
    }

    enum StatusFilter: String, CaseIterable {
        case all = "All"
        case active = "Active"
        case inactive = "Inactive"
    }

    @Environment(AuthenticatedSession.self) private var session
    @State private var accounts: [UserAccount] = []
    @State private var requests: [IndustryPartnerRegistration] = []
    @State private var filter: Filter
    @State private var status: StatusFilter
    @State private var search = ""
    @State private var visibleCount: Int
    @State private var loading = true
    @State private var hasLoaded = false
    @State private var accountsError: String?
    @State private var registrationsError: String?
    @State private var requestID = UUID()

    init(initialFilter: Filter = .partners, initialStatus: StatusFilter = .all) {
        _filter = State(initialValue: initialFilter)
        _status = State(initialValue: initialStatus)
        _visibleCount = State(initialValue: initialFilter == .partners ? 5 : 10)
    }

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredAccounts: [UserAccount] {
        accounts.filter {
            let matchesStatus = status == .all || (status == .active ? $0.status == .active : $0.status != .active)
            return matchesStatus
                && (query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query)
                    || $0.email.localizedCaseInsensitiveContains(query))
        }
    }

    private var filteredRequests: [IndustryPartnerRegistration] {
        requests.filter {
            let statusMatches = filter == .pending ? $0.status == .pending : $0.status == .rejected
            return statusMatches
                && (query.isEmpty || $0.organizationName.localizedCaseInsensitiveContains(query)
                    || $0.contactName.localizedCaseInsensitiveContains(query)
                    || $0.email.localizedCaseInsensitiveContains(query))
        }.sorted {
            if filter == .pending { return $0.createdAt < $1.createdAt }
            return ($0.reviewedAt ?? $0.updatedAt) > ($1.reviewedAt ?? $1.updatedAt)
        }
    }

    var body: some View {
        WorkspacePage(title: "Industry partners") {
            if !loading && accountsError == nil {
                DirectoryAccountMetrics(total: accounts.count, active: accounts.filter { $0.status == .active }.count)
            }
            Text("Directory").font(.title3.bold())
            UfuqSearchField(title: "Search partners or requests", text: $search)
            UfuqFilterBar(
                label: "Industry partner filter", selection: $filter, options: Filter.allCases,
                title: { $0.rawValue }, symbol: { $0.symbol })
            if filter == .partners {
                Menu {
                    Picker("Account status", selection: $status) {
                        ForEach(StatusFilter.allCases, id: \.self) { value in
                            Text(value.rawValue).tag(value)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Status: \(status.rawValue)")
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline)
                    .foregroundStyle(status == .all ? UfuqTheme.ink : UfuqTheme.action)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .glassControl(selected: status != .all)
                }
                .accessibilityLabel("Account status, \(status.rawValue)")
            }

            if loading {
                UfuqLoadingView("Loading industry partners…")
            } else if filter == .partners {
                partnerDirectory
            } else if let registrationsError {
                unavailable("Unable to Load Registrations", message: registrationsError)
            } else if filteredRequests.isEmpty {
                ContentUnavailableView(
                    query.isEmpty
                        ? (filter == .pending ? "No Pending Requests" : "No Rejected Requests")
                        : "No Matching Requests", systemImage: "building.2.crop.circle")
            } else {
                PartnerRegistrationList(requests: filteredRequests, visibleCount: $visibleCount)
            }
        }
        .onChange(of: search) { _, _ in resetPage() }
        .onChange(of: filter) { _, _ in resetPage() }
        .onChange(of: status) { _, _ in resetPage() }
        .task(
            id:
                "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")-\(CoordinatorRefreshCenter.shared.revision)"
        ) {
            await load()
        }
        .onAppear {
            if hasLoaded { Task { await load() } }
        }
        .refreshable { await load() }
    }

    @ViewBuilder
    private var partnerDirectory: some View {
        if let accountsError {
            unavailable("Unable to Load Partners", message: accountsError)
        } else {
            if let registrationsError {
                Label(
                    "Registration details unavailable: \(registrationsError)", systemImage: "exclamationmark.triangle"
                )
                .font(.footnote)
                Button("Retry") { Task { await load() } }.frame(minHeight: 44)
            }
            if filteredAccounts.isEmpty {
                ContentUnavailableView(
                    "No Partners Found", systemImage: "building.2",
                    description: Text("No accounts match the current filters."))
            } else {
                ForEach(Array(filteredAccounts.prefix(visibleCount))) { account in
                    NavigationLink {
                        PartnerAccountDetailView(
                            account: account,
                            registration: requests.first { $0.id == account.id && $0.status == .approved },
                            registrationUnavailable: registrationsError != nil)
                    } label: {
                        UfuqAccountDirectoryRow(
                            userID: account.id, name: account.displayName, email: account.email,
                            status: account.status == .active
                                ? "Active" : (account.status == .pending ? "Pending" : "Inactive"),
                            isActive: account.status == .active)
                    }
                    .buttonStyle(.plain)
                }
                UfuqPaginationControl(visibleCount: $visibleCount, total: filteredAccounts.count, pageSize: 5)
            }
        }
    }

    private func resetPage() {
        visibleCount = filter == .partners ? 5 : 10
    }

    private func unavailable(_ title: String, message: String) -> some View {
        VStack {
            ContentUnavailableView(title, systemImage: "exclamationmark.triangle", description: Text(message))
            Button("Try again") { Task { await load() } }.frame(minHeight: 44)
        }
    }

    @MainActor
    private func load() async {
        let currentRequest = UUID()
        requestID = currentRequest
        accounts = []
        requests = []
        loading = true
        accountsError = nil
        registrationsError = nil
        guard let uid = session.account?.id, session.role == .coordinator else {
            loading = false
            accountsError = "Sign in as a coordinator to view partners."
            registrationsError = "Sign in as a coordinator to view registrations."
            return
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && requestID == currentRequest && session.account?.id == uid
                && session.role == .coordinator
        }
        do {
            let result = try await FirebasePartnerDirectoryService().partners()
            guard isCurrent() else { return }
            accounts = result
        } catch {
            guard isCurrent() else { return }
            accountsError = "Check your connection and coordinator access, then try again."
        }
        do {
            let result = try await FirebasePartnerRegistrationService().allRegistrations()
            guard isCurrent() else { return }
            requests = result
        } catch {
            guard isCurrent() else { return }
            registrationsError = "Check your connection and coordinator access, then try again."
        }
        guard isCurrent() else { return }
        hasLoaded = true
        loading = false
    }
}

private struct PartnerAccountDetailView: View {
    @State var account: UserAccount
    let registration: IndustryPartnerRegistration?
    let registrationUnavailable: Bool
    @State private var confirming = false
    @State private var saving = false
    @State private var error: String?

    @State private var profile: [String: String] = [:]
    @State private var profileFailed = false

    private func value(_ key: String, fallback: String?) -> String? {
        for case let text? in [profile[key], fallback] {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    private func loadProfile() async {
        profileFailed = false
        do {
            let result = try await Firestore.firestore().collection("industryPartnerProfiles")
                .document(account.id).getDocument(source: .server)
            try Task.checkCancellation()
            profile = (result.data() ?? [:]).compactMapValues { $0 as? String }
        } catch { if !Task.isCancelled { profileFailed = true } }
    }

    private var canChangeAccess: Bool {
        account.roles == [.industryPartner] && (account.status == .active || account.status == .suspended)
    }

    var body: some View {
        WorkspacePage(title: "Partner Details") {
            DirectoryAccountSummary(userID: account.id, name: account.displayName, status: account.status) {
                DirectoryDetailRow("Email", account.email, symbol: "envelope")
                if let name = value("organizationName", fallback: registration?.organizationName) {
                    Divider()
                    DirectoryDetailRow("Organisation", name, symbol: "building.2")
                }
                if let job = value("jobTitle", fallback: registration?.jobTitle) {
                    Divider()
                    DirectoryDetailRow("Job title", job, symbol: "briefcase")
                }
                if let phone = value("phone", fallback: registration?.phone) {
                    Divider()
                    DirectoryDetailRow("Phone", phone, symbol: "phone")
                }
                if let site = value("website", fallback: registration?.website) {
                    Divider()
                    DirectoryDetailRow("Website", site, symbol: "globe")
                }
                if let description = value("organizationDescription", fallback: registration?.organizationDescription) {
                    Divider()
                    DirectoryDetailRow("About the organisation", description, symbol: "text.alignleft")
                }
                Divider()
                DirectoryDetailRow("Joined", account.createdAt.formatted(date: .abbreviated, time: .omitted), symbol: "calendar")
            }
            DirectoryEmailButton(address: account.email, title: "Email partner")
            if profileFailed {
                Button("Partner profile unavailable. Retry") { Task { await loadProfile() } }
            }
            if let registration {
                NavigationLink {
                    PartnerRegistrationReviewView(request: registration)
                } label: {
                    DirectoryActionRow(title: "View approved registration", symbol: "doc.text")
                }
                .buttonStyle(.plain)
            } else if registrationUnavailable {
                Text("Registration details are unavailable. Return and retry.")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
            if canChangeAccess {
                DirectoryAccessButton(active: account.status == .active, saving: saving,
                                      title: account.status == .active ? "Revoke access" : "Restore access") {
                    confirming = true
                }
            } else {
                Text(
                    account.roles != [.industryPartner]
                        ? "A trusted administrator must manage access for accounts with multiple roles."
                        : "Pending accounts cannot be changed here."
                )
                .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
        }
        .task(id: account.id) { await loadProfile() }
        .alert(
            account.status == .active ? "Revoke partner access?" : "Restore partner access?", isPresented: $confirming
        ) {
            Button("Cancel", role: .cancel) {}
            Button(
                account.status == .active ? "Revoke access" : "Restore access",
                role: account.status == .active ? .destructive : nil
            ) {
                Task { await changeAccess() }
            }
        } message: {
            Text(
                account.status == .active
                    ? "This suspends the entire account across all projects and postings. Records are kept."
                    : "This restores access to the account's existing projects and postings.")
        }
    }

    @MainActor
    private func changeAccess() async {
        saving = true
        error = nil
        defer { saving = false }
        let activate = account.status == .suspended
        do {
            try await FirebasePartnerDirectoryService().setAccess(active: activate, account: account)
            account.status = activate ? .active : .suspended
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
        } catch {
            self.error = "The access change could not be confirmed. Refresh before trying again."
        }
    }
}
