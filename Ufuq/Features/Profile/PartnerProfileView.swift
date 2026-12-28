import SwiftUI
import UfuqModels

struct PartnerProfileView: View {
    let account: UserAccount
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var organization: PartnerOrganization?
    @State private var loadError: String?
    @State private var showingEditProfile = false

    private var shownAccount: UserAccount { authentication.account ?? account }

    var body: some View {
        WorkspacePage(title: "Profile") {
            ProfileIdentityHeader(
                account: shownAccount,
                details: [organization?.jobTitle ?? "", organization?.organizationName ?? ""],
                onEditProfile: { showingEditProfile = true }
            )

            organisationCard
                .padding(.top, UfuqTheme.contentSpacing)

            ProfileRoleSwitcher(account: shownAccount)
                .padding(.top, UfuqTheme.contentSpacing)
            ProfileSettingsGroup()
                .padding(.top, UfuqTheme.contentSpacing)

            if let error = authentication.errorMessage {
                ProfileErrorCard(message: error)
            }
        }
        .task { await load() }
        .navigationDestination(isPresented: $showingEditProfile) {
            PartnerEditProfileView(
                account: shownAccount,
                organization: organization ?? PartnerOrganization(),
                onSaved: { organization = $0 }
            )
        }
    }

    // MARK: - Organisation

    @ViewBuilder
    private var organisationCard: some View {
        if let organization {
            UfuqGlassCard {
                Label("Organisation", systemImage: "building.2")
                    .font(.headline).foregroundStyle(UfuqTheme.action)
                detail("Organisation", organization.organizationName)
                detail("Job title", organization.jobTitle)
                detail("Email", shownAccount.email)
                detail("Phone", organization.phone)
                if !organization.website.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Website").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        if let url = URL(string: organization.website) {
                            Link(organization.website, destination: url).font(.subheadline)
                        } else {
                            Text(organization.website).font(.subheadline)
                        }
                    }
                }
                detail("About the organisation", organization.organizationDescription)
            }
        } else if let loadError {
            UfuqGlassCard {
                Label("Couldn't load your organisation details", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(loadError).font(.subheadline).foregroundStyle(.secondary)
                Button("Retry") { Task { await load() } }
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
            }
        } else {
            UfuqLoadingView("Loading profile…").frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func detail(_ label: String, _ value: String) -> some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(value).font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func load() async {
        loadError = nil
        do { organization = try await RoleProfileService.loadPartner(uid: account.id) }
        catch { loadError = "Check your internet connection and try again." }
    }
}
