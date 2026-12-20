import SwiftUI
import UfuqModels

struct AlertsView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account, let role = authentication.role,
           [.student, .industryPartner, .supervisor].contains(role) {
            RoleNotificationsView(account: account, role: role).id("\(account.id):\(role.rawValue)")
        } else {
            FeaturePlaceholder(title: "Notifications", symbol: "bell",
                message: "Notifications for this role are not available yet.")
        }
    }
}

private struct RoleNotificationsView: View {
    let role: UserRole
    @State private var store: NotificationsViewModel
    @State private var filter: Filter = .all
    @State private var markingAll = false
    @AppStorage(NotificationPreferenceCategory.clpDeadlines.storageKey) private var clpDeadlines = true
    @AppStorage(NotificationPreferenceCategory.supervisorFeedback.storageKey) private var supervisorFeedback = true
    @AppStorage(NotificationPreferenceCategory.applications.storageKey) private var applications = true
    @AppStorage(NotificationPreferenceCategory.recommendations.storageKey) private var recommendations = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Filter: String, CaseIterable {
        case all = "All"
        case unread = "Unread"
    }

    private enum DayGroup: String, CaseIterable {
        case today = "Today"
        case earlier = "Earlier"
    }

    init(account: UserAccount, role: UserRole) {
        self.role = role
        _store = State(initialValue: NotificationsViewModel(account: account))
    }

    private var preferenceFilter: NotificationPreferenceFilter {
        NotificationPreferenceFilter(
            clpDeadlines: clpDeadlines,
            supervisorFeedback: supervisorFeedback,
            applications: applications,
            recommendations: recommendations
        )
    }

    private var preferredItems: [AppNotification] {
        store.items.filter { preferenceFilter.allows($0) }
    }

    private var hiddenCount: Int {
        store.items.count - preferredItems.count
    }

    private var unreadCount: Int {
        preferredItems.filter { $0.readAt == nil }.count
    }

    private var visibleItems: [AppNotification] {
        filter == .unread ? preferredItems.filter { $0.readAt == nil } : preferredItems
    }

    private func items(in group: DayGroup) -> [AppNotification] {
        visibleItems.filter { Calendar.current.isDateInToday($0.createdAt) == (group == .today) }
    }

    private func enableAllPreferences() {
        clpDeadlines = true
        supervisorFeedback = true
        applications = true
        recommendations = true
    }

    /// Marks each visible unread notification as read through the view model, one at a time,
    /// because the Firestore rules only allow updating readAt on one document per write.
    private func markAllAsRead() async {
        guard !markingAll else { return }
        markingAll = true
        defer { markingAll = false }
        for item in preferredItems where item.readAt == nil {
            await store.markRead(item)
        }
    }

    var body: some View {
        WorkspacePage(title: "Notifications") {
            // Figma order: All / Unread tabs, the unread count with Mark all as read, then the groups.
            filterPicker
            summaryRow

            if store.loading { ProgressView("Loading notifications…") }
            if let error = store.errorMessage {
                UfuqCard {
                    Label("Notification Update Problem", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry") { Task { await store.load() } }.frame(minHeight: 44)
                }
            } else if !store.loading && store.items.isEmpty {
                ContentUnavailableView {
                    Label("No Notifications Yet", systemImage: "bell")
                } description: {
                    Text(role == .student ? "Updates to your applications will appear here." : "Student responses to your offers will appear here.")
                } actions: {
                    if !preferenceFilter.allEnabled {
                        NavigationLink("Notification settings") {
                            NotificationSettingsView()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                }
            } else if !store.loading && preferredItems.isEmpty {
                ContentUnavailableView {
                    Label("Notifications hidden by preferences", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("\(hiddenCount) \(hiddenCount == 1 ? "notification is" : "notifications are") hidden by your Notification settings.")
                } actions: {
                    Button("Show all types") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { enableAllPreferences() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(UfuqTheme.action)
                    .frame(minHeight: 44)

                    NavigationLink("Notification settings") {
                        NotificationSettingsView()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                }
            } else if !preferredItems.isEmpty && visibleItems.isEmpty {
                ContentUnavailableView {
                    Label("No unread notifications", systemImage: "bell.slash")
                } description: {
                    Text("You're all caught up. Switch to All to review earlier updates.")
                } actions: {
                    Button("Show all") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { filter = .all }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                }
            }

            ForEach(DayGroup.allCases, id: \.self) { group in
                let groupItems = items(in: group)
                if !groupItems.isEmpty {
                    Text(group.rawValue)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    ForEach(groupItems) { notification in
                        notificationRow(notification)
                    }
                }
            }

            if hiddenCount > 0 && !preferredItems.isEmpty {
                hiddenByPreferencesBanner
            }

            if store.canLoadMore {
                Button("Load earlier notifications") { Task { await store.load(reset: false) } }
                    .buttonStyle(WorkspaceActionStyle()).disabled(store.loading)
            }
        }
        .task { await store.load() }
        .refreshable { await store.load() }
        .toolbar {
            // Figma: the settings gear sits at the top right of the title bar.
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    NotificationSettingsView()
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(UfuqTheme.ink)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Notification settings")
            }
        }
    }

    private var hiddenByPreferencesBanner: some View {
        UfuqCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    hiddenNoticeText
                    Spacer(minLength: UfuqTheme.compactSpacing)
                    settingsNoticeLink
                }

                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    hiddenNoticeText
                    settingsNoticeLink
                }
            }
        }
    }

    private var hiddenNoticeText: some View {
        Text("\(hiddenCount) \(hiddenCount == 1 ? "notification" : "notifications") hidden by preferences")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var settingsNoticeLink: some View {
        NavigationLink("Settings") {
            NotificationSettingsView()
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(UfuqTheme.action)
        .frame(minHeight: 44)
    }

    // MARK: - All / Unread switcher

    private var filterPicker: some View {
        HStack(spacing: 4) {
            ForEach(Filter.allCases, id: \.self) { option in
                let isSelected = (filter == option)
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { filter = option }
                } label: {
                    Text(option.rawValue)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? UfuqTheme.ink : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(
                            isSelected ? UfuqTheme.accent.opacity(0.18) : Color.clear,
                            in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
    }

    // MARK: - Unread count and Mark all as read

    private var summaryRow: some View {
        HStack {
            Text(unreadCount == 0 ? "All caught up" : "\(unreadCount) unread")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer()

            Button("Mark all as read") {
                Task { await markAllAsRead() }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(unreadCount > 0 ? UfuqTheme.ink : .secondary)
            .disabled(unreadCount == 0 || markingAll)
            .frame(minHeight: 44)
        }
    }

    // MARK: - One notification (Figma card: icon, title, time and dot, message)

    private func iconName(for item: AppNotification) -> String {
        NotificationPreferenceCategory.category(for: item).systemImage
    }

    private func timeText(for date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated))
    }

    @ViewBuilder
    private func notificationRow(_ notification: AppNotification) -> some View {
        NavigationLink {
            notificationDestination(notification)
                .task { await store.markRead(notification) }
        } label: {
            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                ZStack {
                    Circle()
                        .fill(UfuqTheme.accent.opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: iconName(for: notification))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(notification.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Text(timeText(for: notification.createdAt))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if notification.readAt == nil {
                            Circle()
                                .fill(UfuqTheme.gold)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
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
                RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(notification.readAt == nil ? "Unread" : "Read")
    }

    @ViewBuilder
    private func notificationDestination(_ item: AppNotification) -> some View {
        if item.destination == .application {
            if role == .student {
                StudentApplicationStatusDestination(account: store.account, applicationID: item.recordID)
            } else {
                PublisherResponseDestination(account: store.account, applicationID: item.recordID)
            }
        } else {
            ContentUnavailableView("Destination Unavailable", systemImage: "bell",
                description: Text("This notification's destination is not connected yet."))
        }
    }
}

private struct PublisherResponseDestination: View {
    @State private var store: PublisherApplicationsViewModel
    @State private var loaded = false
    let applicationID: String

    init(account: UserAccount, applicationID: String) {
        _store = State(initialValue: PublisherApplicationsViewModel(account: account))
        self.applicationID = applicationID
    }

    var body: some View {
        Group {
            if loaded {
                PublisherApplicationDetailView(store: store, applicationID: applicationID)
            } else if let error = store.errorMessage {
                ContentUnavailableView {
                    Label("Unable to Load Application", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { Task { await load() } }
                }
            } else {
                ProgressView("Loading application…")
            }
        }
        .task { await load() }
    }

    private func load() async {
        await store.load()
        loaded = store.errorMessage == nil
    }
}
