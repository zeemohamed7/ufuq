import SwiftUI
import UfuqModels

/// Notification settings (Figma: "Choose your updates"). Choices are saved on the device with @AppStorage
/// and filter the in-app Notifications list.
struct NotificationSettingsView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(SystemNotificationService.self) private var systemNotifications
    private var preferences: AccountNotificationPreferences

    init(uid: String) {
        preferences = AccountNotificationPreferences(uid: uid)
    }

    private var categories: [NotificationPreferenceCategory] {
        NotificationPreferenceCategory.categories(for: authentication.role)
    }

    var body: some View {
        WorkspaceForm {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Choose your updates")
                    .font(.title2.bold())
                    .foregroundStyle(UfuqTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("Keep the updates that matter to you.")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }

            UfuqCard {
                ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                    if index > 0 { Divider() }
                    NotificationSettingRow(category: category, role: authentication.role, isOn: preferences.binding(for: category))
                }
            }

            if preferences.filter.noneEnabled(for: authentication.role) {
                Label("All notification categories are turned off. New updates will stay hidden until you re-enable a category.",
                      systemImage: "bell.slash")
                    .font(.footnote)
                    .foregroundStyle(UfuqTheme.secondaryText)
                    .padding(.horizontal, 4)
            }

            if systemNotifications.authorizationStatus == .denied {
                SystemNotificationStatusCard()
            }

            if !preferences.filter.allEnabled(for: authentication.role) {
                Button("Turn all updates on") { preferences.enableAll(for: authentication.role) }
                    .buttonStyle(WorkspaceActionStyle())
            }

            Text("Turning off a category hides its alerts and pauses reminders on this device.")
                .font(.footnote)
                .foregroundStyle(UfuqTheme.secondaryText)
                .padding(.horizontal, 4)
        }
        .workspaceScreenTitle("Notification settings", presentation: .pushed)
        .task { await systemNotifications.refreshAuthorizationStatus() }
    }
}

private struct NotificationSettingRow: View {
    let category: NotificationPreferenceCategory
    let role: UserRole?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                Image(systemName: category.systemImage)
                    .font(.body.weight(.medium))
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(category.title(for: role))
                        .font(.body.weight(.medium))
                        .foregroundStyle(UfuqTheme.ink)
                    Text(category.subtitle(for: role))
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            .padding(.vertical, 4)
        }
        .tint(UfuqTheme.action)
        .frame(minHeight: 44)
    }
}
