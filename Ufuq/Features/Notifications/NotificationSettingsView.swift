import SwiftUI

/// Notification settings (Figma: "Choose your updates"). Choices are saved on the device with @AppStorage
/// and filter the in-app Notifications list.
struct NotificationSettingsView: View {
    @AppStorage(NotificationPreferenceCategory.clpDeadlines.storageKey) private var clpDeadlines = true
    @AppStorage(NotificationPreferenceCategory.supervisorFeedback.storageKey) private var supervisorFeedback = true
    @AppStorage(NotificationPreferenceCategory.applications.storageKey) private var applications = true
    @AppStorage(NotificationPreferenceCategory.recommendations.storageKey) private var recommendations = true

    private var preferenceFilter: NotificationPreferenceFilter {
        NotificationPreferenceFilter(
            clpDeadlines: clpDeadlines,
            supervisorFeedback: supervisorFeedback,
            applications: applications,
            recommendations: recommendations
        )
    }

    private func binding(for category: NotificationPreferenceCategory) -> Binding<Bool> {
        switch category {
        case .clpDeadlines: $clpDeadlines
        case .supervisorFeedback: $supervisorFeedback
        case .applications: $applications
        case .recommendations: $recommendations
        }
    }

    private func enableAll() {
        clpDeadlines = true
        supervisorFeedback = true
        applications = true
        recommendations = true
    }

    var body: some View {
        WorkspacePage(title: "Notification settings") {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Choose your updates")
                    .font(.title2.bold())
                    .foregroundStyle(UfuqTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("Keep the updates that matter to you.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            UfuqCard {
                ForEach(Array(NotificationPreferenceCategory.allCases.enumerated()), id: \.element.id) { index, category in
                    if index > 0 { Divider() }
                    NotificationSettingRow(category: category, isOn: binding(for: category))
                }
            }

            if preferenceFilter.noneEnabled {
                Label("All notification categories are turned off. New updates will stay hidden until you re-enable a category.",
                      systemImage: "bell.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }

            if !preferenceFilter.allEnabled {
                Button("Turn all updates on") { enableAll() }
                    .buttonStyle(WorkspaceActionStyle())
            }

            Text("Disabled categories are hidden from your in-app Notifications list on this device. Manage system push permissions in your phone's Settings.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }
}

private struct NotificationSettingRow: View {
    let category: NotificationPreferenceCategory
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
                    Text(category.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(UfuqTheme.ink)
                    Text(category.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .tint(UfuqTheme.action)
        .frame(minHeight: 44)
    }
}
