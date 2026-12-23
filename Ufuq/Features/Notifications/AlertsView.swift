import SwiftUI
import UfuqModels

struct AlertsView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account, let role = authentication.role,
           [.student, .industryPartner, .supervisor, .coordinator].contains(role) {
            RoleNotificationsView(account: account, role: role).id("\(account.id):\(role.rawValue)")
        } else {
            FeaturePlaceholder(title: "Notifications", symbol: "bell",
                message: "Notifications for this role are not available yet.")
        }
    }
}

private enum NotificationEntry: Identifiable {
    case notification(AppNotification)
    case partnerRegistration(IndustryPartnerRegistration)

    var id: String {
        switch self {
        case .notification(let item): "notif-\(item.id)"
        case .partnerRegistration(let registration): "reg-\(registration.id)"
        }
    }

    var sortDate: Date {
        switch self {
        case .notification(let item): item.createdAt
        case .partnerRegistration(let registration): registration.updatedAt
        }
    }

    var title: String {
        switch self {
        case .notification(let item): item.title
        case .partnerRegistration(let registration): "\(registration.organizationName) registered"
        }
    }

    var message: String {
        switch self {
        case .notification(let item):
            return item.message
        case .partnerRegistration(let registration):
            let statusDetail = registration.emailVerifiedAt == nil
                ? "Awaiting email verification"
                : "Email verified — ready for review"
            return "\(registration.contactName) · \(statusDetail)"
        }
    }

    var systemImage: String {
        switch self {
        case .notification(let item):
            NotificationPreferenceCategory.category(for: item).systemImage
        case .partnerRegistration:
            NotificationPreferenceCategory.partnerRegistrations.systemImage
        }
    }

    func isUnread(seenRegistrationTokens: String) -> Bool {
        switch self {
        case .notification(let item):
            item.readAt == nil
        case .partnerRegistration(let registration):
            !PartnerRegistrationAlertState.isSeen(registration, stored: seenRegistrationTokens)
        }
    }
}

private struct RoleNotificationsView: View {
    let role: UserRole
    @State private var store: NotificationsViewModel
    @State private var filter: Filter = .all
    @State private var markingAll = false
    @State private var hasLoaded = false
    @AppStorage(NotificationPreferenceCategory.clpDeadlines.storageKey) private var clpDeadlines = true
    @AppStorage(NotificationPreferenceCategory.supervisorFeedback.storageKey) private var supervisorFeedback = true
    @AppStorage(NotificationPreferenceCategory.applications.storageKey) private var applications = true
    @AppStorage(NotificationPreferenceCategory.recommendations.storageKey) private var recommendations = true
    @AppStorage(NotificationPreferenceCategory.partnerRegistrations.storageKey) private var partnerRegistrations = true
    @AppStorage(NotificationPreferenceCategory.meetings.storageKey) private var meetings = true
    @AppStorage(PartnerRegistrationAlertState.storageKey) private var seenPartnerRegistrations = ""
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
        _store = State(initialValue: NotificationsViewModel(account: account, role: role))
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

    @Environment(ChatInboxStore.self) private var chat: ChatInboxStore?
    @State private var selectedChat: ChatConversationID?
    private var conversations: [ChatInboxRow] { chat?.chatAlerts ?? [] }

    private var allEntries: [NotificationEntry] {
        var entries = store.items.map(NotificationEntry.notification)
        if role == .coordinator {
            entries.append(contentsOf: store.pendingRegistrations.map(NotificationEntry.partnerRegistration))
        }
        return entries.sorted { $0.sortDate > $1.sortDate }
    }

    private var preferredEntries: [NotificationEntry] {
        allEntries.filter { entry in
            switch entry {
            case .notification(let item):
                preferenceFilter.allows(item)
            case .partnerRegistration:
                preferenceFilter.allowsPartnerRegistrations
            }
        }
    }

    private var hiddenCount: Int {
        allEntries.count - preferredEntries.count
    }

    private var unreadCount: Int {
        preferredEntries.filter { $0.isUnread(seenRegistrationTokens: seenPartnerRegistrations) }.count
    }

    private var visibleEntries: [NotificationEntry] {
        filter == .unread
            ? preferredEntries.filter { $0.isUnread(seenRegistrationTokens: seenPartnerRegistrations) }
            : preferredEntries
    }

    private func entries(in group: DayGroup) -> [NotificationEntry] {
        visibleEntries.filter { Calendar.current.isDateInToday($0.sortDate) == (group == .today) }
    }

    private func enableAllPreferences() {
        for category in NotificationPreferenceCategory.categories(for: role) {
            switch category {
            case .clpDeadlines: clpDeadlines = true
            case .supervisorFeedback: supervisorFeedback = true
            case .applications: applications = true
            case .recommendations: recommendations = true
            case .partnerRegistrations: partnerRegistrations = true
            case .meetings: meetings = true
            }
        }
    }

    private var emptyStateMessage: String {
        switch role {
        case .student:
            "Application updates, milestone feedback, and supervisor assignments will appear here."
        case .industryPartner:
            "Student responses to your placement offers will appear here."
        case .supervisor:
            "New project assignments and student milestone submissions will appear here."
        case .coordinator:
            "Pending partner registrations and cohort updates will appear here."
        }
    }

    /// Marks each visible unread notification as read through the view model, one at a time,
    /// because the Firestore rules only allow updating readAt on one document per write.
    private func markAllAsRead() async {
        guard !markingAll else { return }
        markingAll = true
        defer { markingAll = false }
        let registrationsToMark = preferredEntries.compactMap { entry -> IndustryPartnerRegistration? in
            if case .partnerRegistration(let registration) = entry { return registration }
            return nil
        }
        if !registrationsToMark.isEmpty {
            PartnerRegistrationAlertState.markSeen(registrationsToMark, stored: &seenPartnerRegistrations)
        }
        for entry in preferredEntries {
            if case .notification(let item) = entry, item.readAt == nil {
                await store.markRead(item)
            }
        }
    }

    var body: some View {
        WorkspacePage(title: "Notifications") {
            // Figma order: All / Unread tabs, the unread count with Mark all as read, then the groups.
            filterPicker
            if !conversations.isEmpty {
                Text("Unread chats").font(.subheadline.bold())
                ForEach(conversations) { row in
                    Button { selectedChat = row.id } label: {
                        HStack {
                            Image(systemName: row.mentioned ? "at" : "bubble.left.fill")
                                .foregroundStyle(UfuqTheme.action)
                            VStack(alignment: .leading) {
                                Text(row.title).font(.headline)
                                Text(row.mentioned ? "You were mentioned" : "New messages")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(row.unreadCount)").monospacedDigit()
                            Image(systemName: "chevron.right").font(.caption)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            if conversations.isEmpty || !preferredEntries.isEmpty { summaryRow }

            if store.loading { ProgressView("Loading notifications…") }
            if let error = store.errorMessage {
                UfuqCard {
                    Label("Notification Update Problem", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry") { Task { await store.load() } }.frame(minHeight: 44)
                }
            } else if conversations.isEmpty && !store.loading && allEntries.isEmpty {
                ContentUnavailableView {
                    Label("No Notifications Yet", systemImage: "bell")
                } description: {
                    Text(emptyStateMessage)
                } actions: {
                    if !preferenceFilter.allEnabled(for: role) {
                        NavigationLink("Notification settings") {
                            NotificationSettingsView()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                }
            } else if conversations.isEmpty && !store.loading && preferredEntries.isEmpty {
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
            } else if conversations.isEmpty && !preferredEntries.isEmpty && visibleEntries.isEmpty {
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
                let groupEntries = entries(in: group)
                if !groupEntries.isEmpty {
                    Text(group.rawValue)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    ForEach(groupEntries) { entry in
                        entryRow(entry)
                    }
                }
            }

            if hiddenCount > 0 && !preferredEntries.isEmpty {
                hiddenByPreferencesBanner
            }

            if store.canLoadMore {
                Button("Load earlier notifications") { Task { await store.load(reset: false) } }
                    .buttonStyle(WorkspaceActionStyle()).disabled(store.loading)
            }
        }
        .navigationDestination(item: $selectedChat) { id in
            switch id {
            case .project(let projectID): ProjectDiscussionView(projectID: projectID)
            case .room(let projectID, let room): ProjectDiscussionView(projectID: projectID, room: room)
            case .blocker: EmptyView()
            }
        }
        .task {
            await store.load()
            hasLoaded = true
        }
        .onAppear {
            if hasLoaded {
                Task { await store.load() }
            }
        }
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
            Text(!conversations.isEmpty ? "Other alerts (\(unreadCount) unread)" : unreadCount == 0 ? "All caught up" : "\(unreadCount) unread")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer()

            Button(conversations.isEmpty ? "Mark all as read" : "Mark alerts read") {
                Task { await markAllAsRead() }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(unreadCount > 0 ? UfuqTheme.ink : .secondary)
            .disabled(unreadCount == 0 || markingAll)
            .frame(minHeight: 44)
        }
    }

    // MARK: - One notification (Figma card: icon, title, time and dot, message)

    private func timeText(for date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated))
    }

    @ViewBuilder
    private func entryRow(_ entry: NotificationEntry) -> some View {
        let unread = entry.isUnread(seenRegistrationTokens: seenPartnerRegistrations)
        NavigationLink {
            entryDestination(entry)
                .task {
                    switch entry {
                    case .notification(let item):
                        await store.markRead(item)
                    case .partnerRegistration(let registration):
                        PartnerRegistrationAlertState.markSeen([registration], stored: &seenPartnerRegistrations)
                    }
                }
        } label: {
            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                ZStack {
                    Circle()
                        .fill(UfuqTheme.accent.opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: entry.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(entry.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Text(timeText(for: entry.sortDate))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if unread {
                            Circle()
                                .fill(UfuqTheme.gold)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                        }
                    }
                    Text(entry.message)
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
        .accessibilityValue(unread ? "Unread" : "Read")
    }

    @ViewBuilder
    private func entryDestination(_ entry: NotificationEntry) -> some View {
        switch entry {
        case .notification(let item):
            notificationDestination(item)
        case .partnerRegistration:
            PartnerDirectoryView(initialFilter: .pending)
        }
    }

    @ViewBuilder
    private func notificationDestination(_ item: AppNotification) -> some View {
        switch item.destination {
        case .application:
            if role == .student {
                StudentApplicationStatusDestination(account: store.account, applicationID: item.recordID)
            } else if role == .industryPartner {
                PublisherResponseDestination(account: store.account, applicationID: item.recordID)
            } else {
                ContentUnavailableView(
                    "Application Unavailable",
                    systemImage: "doc.text",
                    description: Text("Application notifications are only available to the student or listing publisher.")
                )
            }
        case .project:
            ProjectNotificationDestination(account: store.account, role: role, projectID: item.recordID)
        case .meeting:
            MeetingsView(projectID: item.recordID)
        case .blockerMessage:
            if let blockerID = item.blockerID, let coordinatorID = item.coordinatorID {
                PrivateBlockerConversationView(projectID: item.recordID, blockerID: blockerID,
                                               coordinatorID: coordinatorID)
            } else {
                ContentUnavailableView("Message unavailable", systemImage: "exclamationmark.triangle",
                                       description: Text("This notification is missing its conversation details."))
            }
        case .milestone, .submission:
            MilestoneNotificationDestination(account: store.account, role: role, recordID: item.recordID)
        case .opportunity:
            OpportunityNotificationDestination(opportunityID: item.recordID)
        }
    }
}
