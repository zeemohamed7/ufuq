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
                ProgressView("Loading industry partners…")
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
                            name: account.displayName, email: account.email,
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

    private var canChangeAccess: Bool {
        account.roles == [.industryPartner] && (account.status == .active || account.status == .suspended)
    }

    var body: some View {
        WorkspacePage(title: "Partner Details") {
            VStack(spacing: 8) {
                Text(
                    account.displayName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
                        .uppercased()
                )
                .font(.title2.bold()).foregroundStyle(.white)
                .frame(width: 68, height: 68).background(Color.indigo.opacity(0.5), in: Circle())
                Text(account.displayName).font(.title2.bold())
                Text("Industry partner").font(.subheadline).foregroundStyle(.secondary)
                Text("Account \(account.status.rawValue.capitalized)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(account.status == .active ? .green : .orange)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .background(
                LinearGradient(
                    colors: [Color.indigo.opacity(0.7), Color.purple.opacity(0.25)],
                    startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            WorkspaceSection(title: account.displayName) {
                UfuqCard {
                    Label(account.email, systemImage: "envelope").textSelection(.enabled)
                    Divider()
                    Label("Account \(account.status.rawValue.capitalized)", systemImage: "checkmark.circle")
                }
            }
            if let registration {
                NavigationLink("View approved registration") {
                    PartnerRegistrationReviewView(request: registration)
                }
            } else if registrationUnavailable {
                Text("Registration details are unavailable. Return and retry.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if canChangeAccess {
                if account.status == .active {
                    accessButton.buttonStyle(UfuqDestructiveButtonStyle())
                } else {
                    accessButton.buttonStyle(UfuqPrimaryButtonStyle())
                }
            } else {
                Text(
                    account.roles != [.industryPartner]
                        ? "A trusted administrator must manage access for accounts with multiple roles."
                        : "Pending accounts cannot be changed here."
                )
                .font(.footnote).foregroundStyle(.secondary)
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
        }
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

    private var accessButton: some View {
        Button {
            confirming = true
        } label: {
            Label(
                saving ? "Updating access…" : (account.status == .active ? "Revoke access" : "Restore access"),
                systemImage: account.status == .active ? "exclamationmark.triangle.fill" : "arrow.counterclockwise"
            )
            .frame(maxWidth: .infinity, minHeight: 50)
        }
        .disabled(saving)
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
