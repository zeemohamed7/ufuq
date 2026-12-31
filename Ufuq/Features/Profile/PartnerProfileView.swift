import SwiftUI
import UfuqModels

struct PartnerProfileView: View {
    let account: UserAccount
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(AppTabController.self) private var tabs
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var organization: PartnerOrganization?
    @State private var loadError: String?
    @State private var showingApplicants = false
    @State private var showingEditProfile = false

    private var shownAccount: UserAccount { authentication.account ?? account }

    private var hasOrganisationDetails: Bool {
        guard let organization else { return false }
        return [organization.organizationName, organization.jobTitle, organization.phone,
                organization.website, organization.organizationDescription]
            .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var headerDetails: [String] {
        let job = organization?.jobTitle ?? ""
        let name = organization?.organizationName ?? ""
        let shown = [job, name].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return shown.isEmpty ? [shownAccount.email] : shown
    }

    var body: some View {
        WorkspaceList(title: "Profile") {
            ProfileIdentityHeader(
                account: shownAccount,
                details: headerDetails,
                onEditProfile: { showingEditProfile = true }
            )

            ProfileMenuGroup {
                Button { tabs.open(.postings) } label: {
                    ProfileMenuRow(title: "My postings", symbol: "doc.text")
                }
                .buttonStyle(.plain)
                Divider()
                Button { showingApplicants = true } label: {
                    ProfileMenuRow(title: "Review applicants", symbol: "person")
                }
                .buttonStyle(.plain)
            }
            .padding(.top, UfuqTheme.contentSpacing)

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
        .navigationDestination(isPresented: $showingApplicants) {
            PublisherApplicationsView(account: shownAccount).id(shownAccount.id)
        }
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
        if organization != nil, !hasOrganisationDetails {
            UfuqGlassCard {
                Label("Your organisation", systemImage: "building.2")
                    .font(.headline).foregroundStyle(UfuqTheme.action)
                Text("Tell students about your organisation so they know who is offering the opportunity.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                Button("Add details") { showingEditProfile = true }
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
            }
        } else if let organization {
            UfuqGlassCard {
                organisationHeaderLayout {
                    ZStack {
                        Circle()
                            .fill(UfuqTheme.action.opacity(0.10))
                        Ellipse()
                            .strokeBorder(UfuqTheme.action.opacity(0.35), lineWidth: 1)
                            .frame(width: 68, height: 28)
                            .rotationEffect(.degrees(-30))
                        Image(systemName: "building.2.fill")
                            .font(.title2)
                            .foregroundStyle(UfuqTheme.action)
                        Image(systemName: "sparkle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
                            .offset(x: 25, y: -23)
                    }
                    .frame(width: 68, height: 68)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your organisation")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
                        Text(organization.organizationName.isEmpty ? "Organisation" : organization.organizationName)
                            .font(.title3.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                        if !organization.jobTitle.isEmpty {
                            Text(organization.jobTitle)
                                .font(.subheadline)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !organization.organizationDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(organization.organizationDescription)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()
                VStack(spacing: 12) {
                    organisationContact("Email", value: shownAccount.email, symbol: "envelope")
                    organisationContact("Phone", value: organization.phone, symbol: "phone")
                    organisationContact("Website", value: organization.website, symbol: "globe",
                                        destination: URL(string: organization.website))
                }
            }
        } else if let loadError {
            UfuqGlassCard {
                Label("Couldn't load your organisation details", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(loadError).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                Button("Retry") { Task { await load() } }
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
            }
        } else {
            UfuqPageLoadingView("Loading profile…").frame(maxWidth: .infinity)
        }
    }

    private var organisationHeaderLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
    }

    @ViewBuilder
    private func organisationContact(_ title: String, value: String, symbol: String,
                                     destination: URL? = nil) -> some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 32, height: 32)
                    .background(UfuqTheme.action.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                    if let destination {
                        Link(destination: destination) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(value).fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "arrow.up.right").font(.caption)
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.action)
                        .frame(minHeight: 28, alignment: .leading)
                    } else {
                        Text(value)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func load() async {
        loadError = nil
        do { organization = try await RoleProfileService.loadPartner(uid: account.id) }
        catch { loadError = "Check your internet connection and try again." }
    }
}
