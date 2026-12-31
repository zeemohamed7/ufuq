import SwiftUI
import UfuqModels

// Shared building blocks so supervisor and industry-partner profiles
// look the same as the student and coordinator profiles.

struct ProfileMenuGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .padding(.vertical, 4)
            .ufuqGlass(radius: 16)
    }
}

struct ProfileMenuRow: View {
    let title: String
    let symbol: String
    var value: String?
    var tint: Color = UfuqTheme.action
    var showsChevron = true
    var checked = false

    var body: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium))
            Spacer(minLength: UfuqTheme.compactSpacing)
            if let value {
                Text(value).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
            if checked {
                Image(systemName: "checkmark")
                    .foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct ProfileAboutMe: View {
    let introduction: String?
    /// When set and there is no introduction yet, a small prompt opens the edit screen.
    var onAdd: (() -> Void)?

    var body: some View {
        if let introduction,
           !introduction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("About me").font(.subheadline.weight(.semibold))
                Text(introduction).font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let onAdd {
            Button(action: onAdd) {
                Label("Add a short introduction", systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(UfuqTheme.action)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Appearance and Sign out, the same group the other profiles end with.
struct ProfileSettingsGroup: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppearancePreference.storageKey)
    private var appearanceRawValue = AppearancePreference.defaultValue.rawValue
    @State private var showingAppearance = false

    private var appearance: AppearancePreference {
        AppearancePreference(rawValue: appearanceRawValue) ?? .defaultValue
    }

    var body: some View {
        ProfileMenuGroup {
            Button { showingAppearance = true } label: {
                ProfileMenuRow(title: "Appearance",
                               symbol: colorScheme == .light ? "sun.max" : "moon",
                               value: appearance.title)
            }
            .buttonStyle(.plain)
            Divider()
            Button(role: .destructive) { authentication.signOut() } label: {
                ProfileMenuRow(title: "Sign out", symbol: "rectangle.portrait.and.arrow.right",
                               tint: UfuqTheme.destructive, showsChevron: false)
            }
            .buttonStyle(.plain)
            .foregroundStyle(UfuqTheme.destructive)
        }
        .sheet(isPresented: $showingAppearance) { AppearancePickerSheet() }
    }
}

/// Only shown to people who have more than one role.
struct ProfileRoleSwitcher: View {
    let account: UserAccount
    @Environment(AuthenticatedSession.self) private var authentication

    private var roles: [UserRole] {
        Array(Set(account.roles)).sorted { $0.rawValue < $1.rawValue }
    }

    var body: some View {
        if roles.count > 1 {
            ProfileMenuGroup {
                ForEach(Array(roles.enumerated()), id: \.element) { index, role in
                    if index > 0 { Divider() }
                    Button { authentication.selectRole(role) } label: {
                        ProfileMenuRow(title: role.title, symbol: "person.crop.circle",
                                       showsChevron: false, checked: authentication.role == role)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(authentication.role == role ? "Selected" : "Not selected")
                }
            }
            .accessibilityLabel("Switch workspace")
        }
    }
}

struct ProfileErrorCard: View {
    let message: String

    var body: some View {
        UfuqGlassCard {
            Label("Unable to complete the account action", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(message).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
        }
    }
}

/// A labelled, glass text field used by the role edit-profile screens.
struct ProfileFormField: View {
    let title: String
    @Binding var text: String
    var prompt = ""
    var axis: Axis = .horizontal
    var lines: ClosedRange<Int> = 1...1
    var error: String?
    var counter: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(prompt, text: $text, axis: axis)
                .lineLimit(lines)
                .padding(14)
                .frame(minHeight: 48, alignment: .topLeading)
                .ufuqGlass(radius: 12, interactive: true)
                .validationShake(error)
                .accessibilityLabel(title)
            if let error {
                Text(error).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            } else if let counter {
                Text("\(text.count) / \(counter)")
                    .font(.caption)
                    .foregroundStyle(text.count > counter ? UfuqTheme.destructive : .secondary)
            }
        }
    }
}

/// University-managed identity, displayed without an editable text field.
struct ProfileReadOnlyField: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            Label(value, systemImage: "lock")
                .foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .ufuqGlass(radius: UfuqTheme.controlRadius)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title), \(value), read only")
        }
    }
}
