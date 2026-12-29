import SwiftUI
import UfuqModels

/// Notification settings (Figma: "Choose your updates"). Choices are saved on the device with @AppStorage
/// and filter the in-app Notifications list.
struct NotificationSettingsView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @AppStorage(NotificationPreferenceCategory.clpDeadlines.storageKey) private var clpDeadlines = true
    @AppStorage(NotificationPreferenceCategory.supervisorFeedback.storageKey) private var supervisorFeedback = true
    @AppStorage(NotificationPreferenceCategory.applications.storageKey) private var applications = true
    @AppStorage(NotificationPreferenceCategory.recommendations.storageKey) private var recommendations = true
    @AppStorage(NotificationPreferenceCategory.partnerRegistrations.storageKey) private var partnerRegistrations = true
    @AppStorage(NotificationPreferenceCategory.meetings.storageKey) private var meetings = true

    private var categories: [NotificationPreferenceCategory] {
        NotificationPreferenceCategory.categories(for: authentication.role)
    }

    private var preferenceFilter: NotificationPreferenceFilter {
        NotificationPreferenceFilter(
            clpDeadlines: clpDeadlines,
            supervisorFeedback: supervisorFeedback,
            applications: applications,
            recommendations: recommendations,
            partnerRegistrations: partnerRegistrations,
            meetings: meetings
        )
    }

    private func binding(for category: NotificationPreferenceCategory) -> Binding<Bool> {
        switch category {
        case .clpDeadlines: $clpDeadlines
        case .supervisorFeedback: $supervisorFeedback
        case .applications: $applications
        case .recommendations: $recommendations
        case .partnerRegistrations: $partnerRegistrations
        case .meetings: $meetings
        }
    }

    private func enableAll() {
        for category in categories {
            binding(for: category).wrappedValue = true
        }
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
                    .foregroundStyle(UfuqTheme.secondaryText)
            }

            UfuqCard {
                ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                    if index > 0 { Divider() }
                    NotificationSettingRow(category: category, role: authentication.role, isOn: binding(for: category))
                }
            }

            if preferenceFilter.noneEnabled(for: authentication.role) {
                Label("All notification categories are turned off. New updates will stay hidden until you re-enable a category.",
                      systemImage: "bell.slash")
                    .font(.footnote)
                    .foregroundStyle(UfuqTheme.secondaryText)
                    .padding(.horizontal, 4)
            }

            SystemNotificationStatusCard()

            if !preferenceFilter.allEnabled(for: authentication.role) {
                Button("Turn all updates on") { enableAll() }
                    .buttonStyle(WorkspaceActionStyle())
            }

            Text("Disabled categories hide alerts from your inbox and pause banner or reminder delivery on this device. Banners show while Ufuq is open, and upcoming CLP deadlines and confirmed meetings also remind you outside the app. Instant alerts from other users while the app is fully closed require push server delivery.")
                .font(.footnote)
                .foregroundStyle(UfuqTheme.secondaryText)
                .padding(.horizontal, 4)
        }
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
