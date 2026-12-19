import SwiftUI

/// Notification settings (Figma: "Choose your updates"). The choices are saved on the device with @AppStorage.
struct NotificationSettingsView: View {
    @AppStorage("notif.deadlines") private var clpDeadlines = true
    @AppStorage("notif.feedback") private var supervisorFeedback = true
    @AppStorage("notif.applications") private var applications = true
    @AppStorage("notif.recommendations") private var recommendations = true

    var body: some View {
        WorkspacePage(title: "Notification settings") {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Choose your updates")
                    .font(.title2.bold())
                    .foregroundStyle(UfuqTheme.ink)

                Text("Keep the updates that matter to you.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            UfuqCard {
                NotificationSettingRow(title: "CLP deadlines", systemImage: "list.clipboard", isOn: $clpDeadlines)
                NotificationSettingRow(title: "Supervisor feedback", systemImage: "person", isOn: $supervisorFeedback)
                NotificationSettingRow(title: "Applications", systemImage: "doc.text", isOn: $applications)
                NotificationSettingRow(title: "Recommendations", systemImage: "sparkles", isOn: $recommendations)
            }

            Text("Manage push permissions in your phone's settings.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }
}

private struct NotificationSettingRow: View {
    let title: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Image(systemName: systemImage)
                    .font(.body.weight(.medium))
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 24)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(UfuqTheme.ink)
            }
        }
        .tint(UfuqTheme.action)
        .frame(minHeight: 44)
    }
}
