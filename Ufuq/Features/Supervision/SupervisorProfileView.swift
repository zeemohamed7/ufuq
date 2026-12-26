//
//  SupervisorProfileView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 05/12/2026.
//

import SwiftUI
import UfuqModels

private enum SupervisorAppearancePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func summaryLabel(systemScheme: ColorScheme) -> String {
        switch self {
        case .system:
            return systemScheme == .dark ? "System (Dark)" : "System (Light)"
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        }
    }
}

struct SupervisorProfileView: View {
    var onSelectTab: (AppTab) -> Void = { _ in }

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme

    @AppStorage("ufuq.supervisor.appearance") private var appearanceRawValue = SupervisorAppearancePreference.system.rawValue
    @State private var showingAppearanceSheet = false
    @State private var showingReviews = false

    #if DEBUG
    private let previewAccount: UserAccount?
    #endif

    init(onSelectTab: @escaping (AppTab) -> Void = { _ in }) {
        self.onSelectTab = onSelectTab
        #if DEBUG
        self.previewAccount = nil
        #endif
    }

    #if DEBUG
    fileprivate init(previewAccount: UserAccount, onSelectTab: @escaping (AppTab) -> Void = { _ in }) {
        self.onSelectTab = onSelectTab
        self.previewAccount = previewAccount
    }
    #endif

    private var appearancePreference: SupervisorAppearancePreference {
        SupervisorAppearancePreference(rawValue: appearanceRawValue) ?? .system
    }

    private var activeAccount: UserAccount? {
        #if DEBUG
        if let previewAccount {
            return previewAccount
        }
        #endif
        return authentication.account
    }

    private var assignedRoles: [UserRole] {
        guard let account = activeAccount else { return [] }
        return Array(Set(account.roles)).sorted { $0.rawValue < $1.rawValue }
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: UfuqTheme.spacing) {
                profileHeader
                navigationCard
                settingsCard

                if assignedRoles.count > 1 {
                    assignedRolesCard
                }

                if let error = authentication.errorMessage {
                    errorCard(error)
                }
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(appearancePreference.colorScheme)
        .sheet(isPresented: $showingAppearanceSheet) {
            appearancePickerSheet
        }
        .navigationDestination(isPresented: $showingReviews) {
            ReviewsView(isDemo: false)
        }
    }

    // MARK: - Profile Header

    @ViewBuilder
    private var profileHeader: some View {
        if let account = activeAccount {
            ProfileIdentityHeader(account: account, details: ["Academic Supervisor", account.email])
        }
    }

    // MARK: - Navigation Card

    private var navigationCard: some View {
        UfuqGlassCard {
            profileActionRow(
                title: "Assigned students",
                symbol: "person"
            ) {
                onSelectTab(.students)
            }

            Divider()

            profileActionRow(
                title: "Submission reviews",
                symbol: "list.clipboard"
            ) {
                showingReviews = true
            }
        }
    }

    // MARK: - Settings Card

    private var settingsCard: some View {
        UfuqGlassCard {
            profileActionRow(
                title: "Appearance · \(appearancePreference.summaryLabel(systemScheme: colorScheme))",
                symbol: appearancePreference == .light ? "sun.max" : "moon"
            ) {
                showingAppearanceSheet = true
            }

            Divider()

            profileActionRow(
                title: "Sign out",
                symbol: "rectangle.portrait.and.arrow.right",
                isDestructive: true
            ) {
                authentication.signOut()
            }
        }
    }

    // MARK: - Preserved Shared Account Capabilities

    private var assignedRolesCard: some View {
        UfuqGlassCard {
            Text("Assigned Roles")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            ForEach(Array(assignedRoles.enumerated()), id: \.element) { index, role in
                if index > 0 {
                    Divider()
                }
                Button {
                    authentication.selectRole(role)
                } label: {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        Text(role.title)
                            .font(.subheadline)
                        Spacer(minLength: UfuqTheme.compactSpacing)
                        if authentication.role == role {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(authentication.role == role ? "Selected" : "Not selected")
            }
        }
    }

    private func errorCard(_ error: String) -> some View {
        UfuqGlassCard {
            Label("Unable to Complete the Account Action", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(error)
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
            Text("Try the action again. Contact your coordinator if the problem continues.")
                .font(.footnote)
                .foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    // MARK: - Shared Row Helper

    private func profileActionRow(
        title: String,
        symbol: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(isDestructive ? UfuqTheme.destructive : UfuqTheme.ink)
                    .frame(width: 24)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isDestructive ? UfuqTheme.destructive : UfuqTheme.ink)

                Spacer(minLength: UfuqTheme.compactSpacing)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Appearance Picker Sheet

    private var appearancePickerSheet: some View {
        NavigationStack {
            List {
                Section("Supervisor Profile Appearance") {
                    ForEach(SupervisorAppearancePreference.allCases) { option in
                        Button {
                            appearanceRawValue = option.rawValue
                        } label: {
                            HStack {
                                Text(option.title)
                                    .foregroundStyle(UfuqTheme.ink)
                                Spacer()
                                if appearancePreference == option {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(UfuqTheme.action)
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityValue(appearancePreference == option ? "Selected" : "Not selected")
                    }
                    .listRowBackground(UfuqTheme.surface)
                }

                Section {
                    Text("This setting changes appearance on the Supervisor Profile screen. Applying an appearance override across all tabs and roles requires shared integration in UfuqApp.")
                        .font(.footnote)
                        .foregroundStyle(UfuqTheme.secondaryText)
                        .listRowBackground(UfuqTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background { WorkspaceBackground() }
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showingAppearanceSheet = false
                    }
                }
            }
        }
        .preferredColorScheme(appearancePreference.colorScheme)
    }

}

// MARK: - Previews

#if DEBUG
private extension UserAccount {
    static var supervisorPreviewSample: UserAccount {
        UserAccount(
            id: "preview-supervisor",
            displayName: "Dr House",
            email: "drhouse@polytechnic.bh",
            roles: [.supervisor],
            status: .active,
            avatar: nil,
            createdAt: Date(),
            updatedAt: Date()
        )
    }
}
#endif

#Preview("Light Mode") {
    NavigationStack {
        SupervisorProfileView(previewAccount: .supervisorPreviewSample)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    NavigationStack {
        SupervisorProfileView(previewAccount: .supervisorPreviewSample)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}
