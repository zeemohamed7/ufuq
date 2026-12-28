import FirebaseFirestore
import Foundation
import Observation
import SwiftUI
import UIKit
import UfuqModels
@preconcurrency import UserNotifications

private enum NotificationCenterBridge {
    nonisolated static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    nonisolated static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    nonisolated static func setBadgeCount(_ count: Int) async {
        try? await UNUserNotificationCenter.current().setBadgeCount(max(0, count))
    }

    nonisolated static func postImmediate(_ payloads: [LocalNotificationPayload]) async {
        let center = UNUserNotificationCenter.current()
        for payload in payloads {
            let request = UNNotificationRequest(
                identifier: payload.id,
                content: makeContent(for: payload),
                trigger: nil
            )
            try? await center.add(request)
        }
    }

    nonisolated static func replaceReminders(_ payloads: [LocalNotificationPayload]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let oldReminderIDs = pending.map(\.identifier).filter {
            $0.hasPrefix(LocalNotificationPayload.reminderPrefix)
        }
        if !oldReminderIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldReminderIDs)
        }

        let now = Date()
        let calendar = Calendar.current
        for payload in payloads {
            guard let fireDate = payload.fireDate, fireDate > now else { continue }
            let components = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: fireDate
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(
                identifier: payload.id,
                content: makeContent(for: payload),
                trigger: trigger
            )
            try? await center.add(request)
        }
    }

    nonisolated static func clearUfuqNotifications() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let pendingIDs = pending.map(\.identifier).filter(isOwnedIdentifier)
        if !pendingIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
        }

        let delivered = await center.deliveredNotifications()
        let deliveredIDs = delivered.map(\.request.identifier).filter(isOwnedIdentifier)
        if !deliveredIDs.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: deliveredIDs)
        }

        try? await center.setBadgeCount(0)
    }

    nonisolated private static func isOwnedIdentifier(_ id: String) -> Bool {
        id.hasPrefix(LocalNotificationPayload.reminderPrefix)
            || id.hasPrefix(LocalNotificationPayload.livePrefix)
    }

    nonisolated private static func makeContent(for payload: LocalNotificationPayload) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        content.userInfo = payload.userInfo
        return content
    }
}

private final class SystemNotificationCenterDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        nonisolated(unsafe) let callback = completionHandler
        DispatchQueue.main.async {
            callback([.banner, .list, .sound, .badge])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let shouldOpenAlerts =
            response.actionIdentifier == UNNotificationDefaultActionIdentifier
            && (response.notification.request.content.userInfo[LocalNotificationPayload.routeKey] as? String)
                == LocalNotificationPayload.alertsRoute

        nonisolated(unsafe) let callback = completionHandler
        DispatchQueue.main.async {
            if shouldOpenAlerts {
                MainActor.assumeIsolated {
                    SystemNotificationService.shared.markPendingAlertsOpen()
                }
            }
            callback()
        }
    }
}

@MainActor
@Observable
final class SystemNotificationService {
    static let shared = SystemNotificationService()

    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    private(set) var pendingAlertsOpen = false

    private let delegate = SystemNotificationCenterDelegate()
    private var configured = false
    private var activeKey: String?
    private var currentUID: String?
    private var currentRole: UserRole?
    private var sessionGeneration = UUID()

    private var notificationsListener: ListenerRegistration?
    private var registrationsListener: ListenerRegistration?
    private var unreadNotifications: [AppNotification]?
    private var pendingRegistrations: [IndustryPartnerRegistration] = []
    private var chatUnreadCount = 0
    private var tracker = ForegroundBannerTracker()
    private var promptedAccountIDs: Set<String> = []
    private var reminderRefreshTask: Task<Void, Never>?
    private var defaultsObserverTask: Task<Void, Never>?
    private var lastObservedFilter = NotificationPreferenceFilter.current()
    private var lastObservedSeenRegistrations = ""

    private init() {}

    var isAuthorized: Bool {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            true
        default:
            false
        }
    }

    func configure() {
        guard !configured else { return }
        configured = true
        UNUserNotificationCenter.current().delegate = delegate
    }

    func markPendingAlertsOpen() {
        pendingAlertsOpen = true
    }

    func consumePendingAlertsOpen() -> Bool {
        guard pendingAlertsOpen else { return false }
        pendingAlertsOpen = false
        return true
    }

    func refreshAuthorizationStatus() async {
        authorizationStatus = await NotificationCenterBridge.authorizationStatus()
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        configure()
        let granted = await NotificationCenterBridge.requestAuthorization()
        await refreshAuthorizationStatus()
        if granted {
            await updateBadgeCount()
            await refreshScheduledReminders()
        }
        return granted
    }

    func start(uid: String, role: UserRole) async {
        configure()
        let key = "\(uid):\(role.rawValue)"
        if activeKey == key {
            await refreshAuthorizationStatus()
            scheduleReminderRefresh()
            return
        }

        let previousRoleOrUserChanged = activeKey != nil
        stop(clearDeliveredAndBadge: previousRoleOrUserChanged)

        activeKey = key
        currentUID = uid
        currentRole = role
        let generation = UUID()
        sessionGeneration = generation

        await NotificationCenterBridge.clearUfuqNotifications()
        guard sessionGeneration == generation else { return }

        await refreshAuthorizationStatus()
        guard sessionGeneration == generation else { return }

        if authorizationStatus == .notDetermined && promptedAccountIDs.insert(uid).inserted {
            _ = await NotificationCenterBridge.requestAuthorization()
            guard sessionGeneration == generation else { return }
            await refreshAuthorizationStatus()
            guard sessionGeneration == generation else { return }
        }

        attachListeners(uid: uid, role: role, generation: generation)
        await refreshScheduledReminders()
    }

    func handleAppDidBecomeActive() async {
        await refreshAuthorizationStatus()
        await updateBadgeCount()
        if currentUID != nil {
            scheduleReminderRefresh()
        }
    }

    func preferencesDidChange() {
        Task { @MainActor in
            await updateBadgeCount()
            await refreshScheduledReminders()
        }
    }

    func updateChatUnreadCount(_ count: Int) {
        let clamped = max(0, count)
        guard clamped != chatUnreadCount else { return }
        chatUnreadCount = clamped
        Task { @MainActor in
            await updateBadgeCount()
        }
    }

    func scheduleReminderRefresh() {
        guard currentUID != nil, currentRole != nil else { return }
        reminderRefreshTask?.cancel()
        reminderRefreshTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await refreshScheduledReminders()
        }
    }

    func refreshScheduledReminders() async {
        guard let uid = currentUID, let role = currentRole else { return }
        let generation = sessionGeneration

        let status = await NotificationCenterBridge.authorizationStatus()
        authorizationStatus = status
        guard sessionGeneration == generation, isAuthorized else { return }

        let preferences = NotificationPreferenceFilter.current().localPlannerPreferences
        if !preferences.clpDeadlines && !preferences.meetings {
            await NotificationCenterBridge.replaceReminders([])
            return
        }

        do {
            let projectService = FirebaseProjectService()
            let projects = try await projectService.projects(uid: uid, role: role)
            try Task.checkCancellation()
            guard sessionGeneration == generation else { return }

            let activeProjects = projects.filter { $0.status == .active }
            if activeProjects.isEmpty {
                await NotificationCenterBridge.replaceReminders([])
                return
            }

            var timelinesByProjectID: [String: JourneyTimeline] = [:]
            if role == .student && preferences.clpDeadlines {
                for project in activeProjects {
                    try Task.checkCancellation()
                    if let timeline = try? await projectService.journey(project: project, uid: uid, role: role) {
                        timelinesByProjectID[project.id] = timeline
                    }
                }
            }

            var meetingRequests: [MeetingRequest] = []
            var teamMeetings: [ProjectMeeting] = []
            if preferences.meetings && role != .industryPartner {
                if role != .coordinator {
                    if let inbox = try? await FirebaseMeetingService().loadInbox(
                        uid: uid,
                        role: role,
                        projects: activeProjects,
                        resolveNames: false
                    ) {
                        meetingRequests = inbox.requests
                    }
                }
                if let team = try? await FirebaseTeamMeetingService().load(
                    projects: activeProjects,
                    uid: uid,
                    coordinator: role == .coordinator
                ) {
                    teamMeetings = team
                }
            }

            try Task.checkCancellation()
            guard sessionGeneration == generation else { return }

            let plans = LocalNotificationPlanner.plannedReminders(
                uid: uid,
                role: role,
                projects: activeProjects,
                timelinesByProjectID: timelinesByProjectID,
                meetingRequests: meetingRequests,
                teamMeetings: teamMeetings,
                preferences: preferences
            )
            await NotificationCenterBridge.replaceReminders(plans)
        } catch {
            // Leave existing scheduled reminders intact if network fetch fails or task cancels.
        }
    }

    func handleSignOut() {
        stop(clearDeliveredAndBadge: true)
    }

    func stop(clearDeliveredAndBadge: Bool = false) {
        reminderRefreshTask?.cancel()
        reminderRefreshTask = nil
        defaultsObserverTask?.cancel()
        defaultsObserverTask = nil
        notificationsListener?.remove()
        notificationsListener = nil
        registrationsListener?.remove()
        registrationsListener = nil

        sessionGeneration = UUID()
        activeKey = nil
        currentUID = nil
        currentRole = nil
        unreadNotifications = nil
        pendingRegistrations = []
        chatUnreadCount = 0
        pendingAlertsOpen = false
        tracker.reset()

        if clearDeliveredAndBadge {
            Task {
                await NotificationCenterBridge.clearUfuqNotifications()
            }
        }
    }

    private func attachListeners(uid: String, role: UserRole, generation: UUID) {
        guard FirebaseBootstrap.status == .ready else { return }
        lastObservedFilter = NotificationPreferenceFilter.current()
        lastObservedSeenRegistrations = UserDefaults.standard.string(forKey: PartnerRegistrationAlertState.storageKey) ?? ""
        observePreferenceChanges(generation: generation)
        let db = Firestore.firestore()

        notificationsListener = db.collection("users").document(uid).collection("notifications")
            .whereField("readAt", isEqualTo: NSNull())
            .addSnapshotListener { [weak self] snapshot, error in
                let isFromCache = snapshot?.metadata.isFromCache ?? true
                let decoded: [AppNotification]?
                if error == nil, let documents = snapshot?.documents {
                    decoded = documents.compactMap { document in
                        guard let item = try? document.data(as: AppNotification.self),
                              item.id == document.documentID else { return nil }
                        return item
                    }
                } else {
                    decoded = nil
                }

                Task { @MainActor [weak self] in
                    guard let self, self.sessionGeneration == generation else { return }
                    self.handleNotificationsSnapshot(decoded, isFromCache: isFromCache)
                }
            }

        if role == .coordinator {
            registrationsListener = db.collection("industryPartnerRegistrations")
                .whereField("status", isEqualTo: "pending")
                .addSnapshotListener { [weak self] snapshot, error in
                    let isFromCache = snapshot?.metadata.isFromCache ?? true
                    let records: [IndustryPartnerRegistration]
                    if error == nil, let documents = snapshot?.documents {
                        records = documents.compactMap { document in
                            guard let item = try? document.data(as: IndustryPartnerRegistration.self),
                                  item.id == document.documentID else { return nil }
                            return item
                        }
                    } else {
                        records = []
                    }

                    Task { @MainActor [weak self] in
                        guard let self, self.sessionGeneration == generation else { return }
                        self.handleRegistrationsSnapshot(records, isFromCache: isFromCache)
                    }
                }
        }
    }

    private func handleNotificationsSnapshot(_ decoded: [AppNotification]?, isFromCache: Bool) {
        unreadNotifications = decoded
        Task { @MainActor in
            await updateBadgeCount()
        }

        guard let decoded else { return }
        guard !isFromCache else { return }

        let filter = NotificationPreferenceFilter.current()
        let fresh = tracker.consume(notifications: decoded) { filter.allows($0) }
        if !fresh.isEmpty {
            if fresh.contains(where: { payload in
                payload.destination == NotificationDestination.meeting.rawValue
                    || payload.destination == NotificationDestination.milestone.rawValue
                    || payload.destination == NotificationDestination.clpStructure.rawValue
            }) {
                scheduleReminderRefresh()
            }
            if isAuthorized {
                Task {
                    await NotificationCenterBridge.postImmediate(fresh)
                }
            }
        }
    }

    private func handleRegistrationsSnapshot(_ records: [IndustryPartnerRegistration], isFromCache: Bool) {
        pendingRegistrations = records
        Task { @MainActor in
            await updateBadgeCount()
        }

        guard !isFromCache else { return }
        let filter = NotificationPreferenceFilter.current()
        let fresh = tracker.consumePartnerRegistrations(records, enabled: filter.allowsPartnerRegistrations)
        if !fresh.isEmpty && isAuthorized {
            Task {
                await NotificationCenterBridge.postImmediate(fresh)
            }
        }
    }

    private func updateBadgeCount() async {
        guard currentUID != nil else { return }
        let filter = NotificationPreferenceFilter.current()
        let seenStored = UserDefaults.standard.string(forKey: PartnerRegistrationAlertState.storageKey) ?? ""
        let unseenPending = pendingRegistrations.filter {
            !PartnerRegistrationAlertState.isSeen($0, stored: seenStored)
        }.count

        let count = ForegroundBannerTracker.badgeCount(
            unreadNotifications: unreadNotifications,
            unseenPendingRegistrations: unseenPending,
            chatAlertCount: chatUnreadCount,
            role: currentRole,
            partnerRegistrationsEnabled: filter.allowsPartnerRegistrations
        ) { filter.allows($0) }

        await NotificationCenterBridge.setBadgeCount(count)
    }

    private func observePreferenceChanges(generation: UUID) {
        defaultsObserverTask?.cancel()
        defaultsObserverTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UserDefaults.didChangeNotification) {
                guard !Task.isCancelled, let self, self.sessionGeneration == generation else { break }
                self.handleUserDefaultsChange()
            }
        }
    }

    private func handleUserDefaultsChange() {
        let nextFilter = NotificationPreferenceFilter.current()
        let nextSeen = UserDefaults.standard.string(forKey: PartnerRegistrationAlertState.storageKey) ?? ""
        let filterChanged = nextFilter != lastObservedFilter
        let seenChanged = nextSeen != lastObservedSeenRegistrations
        guard filterChanged || seenChanged else { return }

        let reminderSettingsChanged = nextFilter.localPlannerPreferences != lastObservedFilter.localPlannerPreferences
        lastObservedFilter = nextFilter
        lastObservedSeenRegistrations = nextSeen

        Task { @MainActor in
            await updateBadgeCount()
        }
        if reminderSettingsChanged {
            scheduleReminderRefresh()
        }
    }
}

struct SystemNotificationStatusCard: View {
    @Environment(SystemNotificationService.self) private var systemNotifications
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        UfuqCard {
            switch systemNotifications.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                Label("Device alerts are active", systemImage: "bell.badge")
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Text("Banners drop in while Ufuq is open, and upcoming deadlines and confirmed meetings alert you outside the app.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .denied:
                Label("Device alerts turned off", systemImage: "bell.slash")
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Text("Allow notifications in iOS Settings to receive banner alerts and upcoming deadline or meeting reminders.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                .buttonStyle(WorkspaceActionStyle())
            case .notDetermined:
                Label("Enable banner & lock screen alerts", systemImage: "bell.badge")
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Text("Turn on system notifications for live in-app banners and upcoming deadline or meeting reminders.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Allow notifications") {
                    Task { await systemNotifications.requestAuthorization() }
                }
                .buttonStyle(WorkspaceActionStyle())
            @unknown default:
                Label("Check device notification settings", systemImage: "bell")
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
            }
        }
        .task {
            await systemNotifications.refreshAuthorizationStatus()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await systemNotifications.handleAppDidBecomeActive() }
            }
        }
    }
}
