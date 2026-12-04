import Observation
import SwiftUI
import UfuqModels

// MARK: - Notification Model & Sample Fixtures
struct DemoNotification: Identifiable, Hashable {
    let id: String
    let title: String
    let message: String
    let timestamp: String
    let group: Group
    let systemImage: String
    var isUnread: Bool

    enum Group: String, CaseIterable {
        case today = "Today"
        case earlier = "Earlier"
    }
}

private enum NotificationFixtures {
    static let initial: [DemoNotification] = [
        DemoNotification(
            id: "notif-1",
            title: "Checkpoint due soon",
            message: "Your progress update is due on 22 Oct.",
            timestamp: "10m",
            group: .today,
            systemImage: "list.clipboard",
            isUnread: true
        ),
        DemoNotification(
            id: "notif-2",
            title: "Dr House left feedback",
            message: "Add test evidence and clarify your contribution.",
            timestamp: "09:10",
            group: .today,
            systemImage: "person",
            isUnread: true
        ),
        DemoNotification(
            id: "notif-3",
            title: "Application under review",
            message: "Mobile development placement · Submitted 18 Oct.",
            timestamp: "18 Oct",
            group: .earlier,
            systemImage: "doc.text",
            isUnread: false
        )
    ]
}

// MARK: - MVVM ViewModel (Keeps Read State Across Navigation)
@MainActor
@Observable
final class NotificationsViewModel {
    static let shared = NotificationsViewModel()

    var notifications: [DemoNotification] = NotificationFixtures.initial

    var unreadCount: Int {
        notifications.filter(\.isUnread).count
    }

    func visibleNotifications(onlyUnread: Bool) -> [DemoNotification] {
        onlyUnread ? notifications.filter(\.isUnread) : notifications
    }

    func items(for group: DemoNotification.Group, onlyUnread: Bool) -> [DemoNotification] {
        visibleNotifications(onlyUnread: onlyUnread).filter { $0.group == group }
    }

    func markAsRead(_ id: String) {
        guard let index = notifications.firstIndex(where: { $0.id == id }) else { return }
        notifications[index].isUnread = false
    }

    func markAllAsRead() {
        for index in notifications.indices {
            notifications[index].isUnread = false
        }
    }
}

// MARK: - Main Screen Opened by the Header Bell 🔔
struct AlertsView: View {
    var body: some View {
        NotificationsContentView()
            .background(UfuqTheme.background.ignoresSafeArea())
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        NotificationSettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body.weight(.medium))
                            .foregroundStyle(UfuqTheme.ink)
                    }
                    .accessibilityLabel("Notification settings")
                }
            }
    }
}

// MARK: - Reusable Notifications Feed (Matches Figma 1:1)
struct NotificationsContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: Filter = .all
    private let viewModel = NotificationsViewModel.shared

    private enum Filter: String, CaseIterable {
        case all = "All"
        case unread = "Unread"
    }

    private var onlyUnread: Bool {
        filter == .unread
    }

    var body: some View {
        let visible = viewModel.visibleNotifications(onlyUnread: onlyUnread)

        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {

                // 1. All / Unread Pill Switcher
                HStack(spacing: 4) {
                    ForEach(Filter.allCases, id: \.self) { option in
                        let isSelected = (filter == option)
                        Button {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                filter = option
                            }
                        } label: {
                            Text(option.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? UfuqTheme.ink : .secondary)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 38)
                                .background(
                                    isSelected ? UfuqTheme.accent.opacity(0.18) : Color.clear,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(UfuqTheme.surface, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(UfuqTheme.border, lineWidth: 1)
                }

                // 2. Unread Count + Mark All as Read Row
                HStack {
                    Text(viewModel.unreadCount == 0 ? "All caught up" : "\(viewModel.unreadCount) unread")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button("Mark all as read") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            viewModel.markAllAsRead()
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(viewModel.unreadCount > 0 ? UfuqTheme.ink : .secondary)
                    .disabled(viewModel.unreadCount == 0)
                    .frame(minHeight: 44)
                }

                // 3. Notification Groups (Today / Earlier) or Empty State
                if visible.isEmpty {
                    ContentUnavailableView {
                        Label("No unread notifications", systemImage: "bell.slash")
                    } description: {
                        Text("You're all caught up. Switch to All to review earlier updates.")
                    } actions: {
                        Button("Show all") {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                filter = .all
                            }
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                    .padding(.top, 24)
                } else {
                    ForEach(DemoNotification.Group.allCases, id: \.self) { group in
                        let groupItems = viewModel.items(for: group, onlyUnread: onlyUnread)
                        if !groupItems.isEmpty {
                            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                                Text(group.rawValue)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)

                                ForEach(groupItems) { item in
                                    NotificationCardRow(notification: item) {
                                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                            viewModel.markAsRead(item.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.bottom, 32)
        }
        .background(UfuqTheme.background.ignoresSafeArea())
    }
}

// MARK: - Single Notification Card
private struct NotificationCardRow: View {
    let notification: DemoNotification
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                ZStack {
                    Circle()
                        .fill(UfuqTheme.accent.opacity(0.18))
                        .frame(width: 40, height: 40)

                    Image(systemName: notification.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(notification.title)
                            .font(.headline)
                            .foregroundStyle(UfuqTheme.ink)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            Text(notification.timestamp)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)

                            if notification.isUnread {
                                Circle()
                                    .fill(UfuqTheme.gold)
                                    .frame(width: 8, height: 8)
                            }
                        }
                    }

                    Text(notification.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(notification.isUnread ? "Unread" : "Read")
    }
}

// MARK: - Notification Settings Screen (Matches Figma 1:1)
struct NotificationSettingsView: View {
    @AppStorage("notif.deadlines") private var clpDeadlines = true
    @AppStorage("notif.feedback") private var supervisorFeedback = true
    @AppStorage("notif.applications") private var applications = true
    @AppStorage("notif.recommendations") private var recommendations = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {

                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Choose your updates")
                        .font(.title2.bold())
                        .foregroundStyle(UfuqTheme.ink)

                    Text("Keep the updates that matter to you.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                UfuqCard {
                    NotificationSettingRow(
                        title: "CLP deadlines",
                        systemImage: "list.clipboard",
                        isOn: $clpDeadlines
                    )

                    NotificationSettingRow(
                        title: "Supervisor feedback",
                        systemImage: "person",
                        isOn: $supervisorFeedback
                    )

                    NotificationSettingRow(
                        title: "Applications",
                        systemImage: "doc.text",
                        isOn: $applications
                    )

                    NotificationSettingRow(
                        title: "Recommendations",
                        systemImage: "sparkles",
                        isOn: $recommendations
                    )
                }

                Text("Manage push permissions in your phone's settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(UfuqTheme.spacing)
        }
        .background(UfuqTheme.background.ignoresSafeArea())
        .navigationTitle("Notification settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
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
