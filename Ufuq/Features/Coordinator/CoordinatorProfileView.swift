import SwiftUI
import UfuqModels

struct CoordinatorProfileView: View {
    let account: UserAccount
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppearancePreference.storageKey)
    private var appearanceRawValue = AppearancePreference.defaultValue.rawValue
    @State private var showingAppearance = false
    private enum MenuDestination: Hashable { case cohorts, assignments, structure }
    @State private var selectedDestination: MenuDestination?
    @State private var showingEditProfile = false

    private var appearance: AppearancePreference {
        AppearancePreference(rawValue: appearanceRawValue) ?? .defaultValue
    }

    private var assignedRoles: [UserRole] {
        Array(Set(account.roles)).sorted { $0.rawValue < $1.rawValue }
    }

    var body: some View {
        WorkspaceList(title: "Profile") {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                ProfileIdentityHeader(
                    account: account,
                    details: ["Coordinator"],
                    onEditProfile: { showingEditProfile = true }
                )

                if let introduction = account.introduction, !introduction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("About me").font(.subheadline.weight(.semibold))
                        Text(introduction).font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            menuGroup {
                navigationRow("Manage cohorts", symbol: "person.3", destination: .cohorts)
                Divider()
                navigationRow("Supervisor assignments", symbol: "person.crop.circle.badge.checkmark", destination: .assignments)
                Divider()
                navigationRow("CLP structure", symbol: "list.bullet.indent", destination: .structure)
            }
            .padding(.top, UfuqTheme.contentSpacing)

            if assignedRoles.count > 1 {
                menuGroup {
                    ForEach(Array(assignedRoles.enumerated()), id: \.element) { index, role in
                        if index > 0 { Divider() }
                        Button {
                            authentication.selectRole(role)
                        } label: {
                            row(role.title, symbol: "person.crop.circle") {
                                if authentication.role == role {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(UfuqTheme.action)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(authentication.role == role ? "Selected" : "Not selected")
                    }
                }
                .padding(.top, UfuqTheme.contentSpacing)
                .accessibilityLabel("Switch workspace")
            }

            menuGroup {
                Button { showingAppearance = true } label: {
                    row("Appearance", symbol: colorScheme == .light ? "sun.max" : "moon") {
                        Text(appearance.title).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(UfuqTheme.secondaryText)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                Divider()
                Button(role: .destructive) { authentication.signOut() } label: {
                    row("Sign out", symbol: "rectangle.portrait.and.arrow.right", tint: UfuqTheme.destructive) {
                        EmptyView()
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(UfuqTheme.destructive)
            }
            .padding(.top, UfuqTheme.contentSpacing)

            if let error = authentication.errorMessage {
                UfuqGlassCard {
                    Label("Unable to complete the account action", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
        .sheet(isPresented: $showingAppearance) { AppearancePickerSheet() }
        .navigationDestination(item: $selectedDestination) { destination in
            switch destination {
            case .cohorts: ManageCohortsView()
            case .assignments: SupervisorAssignmentsView()
            case .structure: StructureView(presentation: .pushed)
            }
        }
        .navigationDestination(isPresented: $showingEditProfile) {
            CoordinatorEditProfileView(account: account)
        }
    }

    private func navigationRow(_ title: String, symbol: String, destination: MenuDestination) -> some View {
        Button { selectedDestination = destination } label: {
            row(title, symbol: symbol) {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
    }

    private func icon(_ symbol: String, tint: Color = UfuqTheme.action) -> some View {
        Image(systemName: symbol)
            .font(.title3)
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
    }

    private func row<Trailing: View>(
        _ title: String,
        symbol: String,
        tint: Color = UfuqTheme.action,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            icon(symbol, tint: tint)
            Text(title).font(.subheadline.weight(.medium))
            Spacer(minLength: UfuqTheme.compactSpacing)
            trailing()
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func menuGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .padding(.vertical, 4)
            .ufuqGlass(radius: 16)
    }
}
