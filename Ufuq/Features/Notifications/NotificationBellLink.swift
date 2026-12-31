import FirebaseFirestore
import SwiftUI
import UfuqModels

/// Read-only listener for the signed-in user's unread notifications across all roles.
struct NotificationBellLink: View {
    var showsGlass = true
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let uid = authentication.account?.id {
            AccountNotificationBell(uid: uid, showsGlass: showsGlass).id(uid)
        }
    }
}

private struct AccountNotificationBell: View {
    @Environment(AuthenticatedSession.self) private var authentication
    let showsGlass: Bool
    private var preferences: AccountNotificationPreferences
    @AppStorage private var seenPartnerRegistrations: String

    init(uid: String, showsGlass: Bool) {
        self.showsGlass = showsGlass
        preferences = AccountNotificationPreferences(uid: uid)
        _seenPartnerRegistrations = AppStorage(wrappedValue: "", PartnerRegistrationAlertState.key(for: uid))
    }

    @State private var unreadNotifications: [AppNotification]?
    @State private var pendingRegistrations: [IndustryPartnerRegistration] = []
    @State private var notificationsListener: ListenerRegistration?
    @State private var registrationsListener: ListenerRegistration?
    @State private var activeKey: String?

    private var sessionKey: String {
        "\(authentication.account?.id ?? ""):\(authentication.role?.rawValue ?? "")"
    }

    @Environment(ChatInboxStore.self) private var chat: ChatInboxStore?

    private var unreadCount: Int? {
        let conversations = chat?.chatAlerts.count ?? 0
        return (personalCount ?? 0) + conversations
    }

    private var personalCount: Int? {
        guard let unreadNotifications else {
            guard authentication.role == .coordinator, preferences.filter.allowsPartnerRegistrations else { return nil }
            let count = unseenRegistrationCount
            return count > 0 ? count : nil
        }
        let filteredPersonal = unreadNotifications.filter { preferences.filter.allows($0) }.count
        let filteredRegistrations = (authentication.role == .coordinator && preferences.filter.allowsPartnerRegistrations)
            ? unseenRegistrationCount : 0
        return filteredPersonal + filteredRegistrations
    }

    private var unseenRegistrationCount: Int {
        pendingRegistrations.filter {
            !PartnerRegistrationAlertState.isSeen($0, stored: seenPartnerRegistrations)
        }.count
    }

    var body: some View {
        NavigationLink { AlertsView() } label: {
            Image(systemName: "bell")
                .font(.title3)
                .foregroundStyle(UfuqTheme.ink)
                .frame(width: 44, height: 44)
                .padding(4)
                .background {
                    if showsGlass {
                        Color.clear.ufuqGlass(radius: 26, interactive: true)
                    }
                }
                .contentShape(Circle())
                .overlay(alignment: .topTrailing) {
                    if let unreadCount, unreadCount > 0 {
                        UfuqUnreadBadge(count: unreadCount)
                            .padding(6)
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(unreadCount.map { "Notifications, \($0) unread" } ?? "Notifications")
        .task(id: sessionKey) { observeUnread() }
        .onDisappear { stopObserving() }
    }

    private func observeUnread() {
        stopObserving()
        guard FirebaseBootstrap.status == .ready,
              let role = authentication.role,
              [.student, .industryPartner, .supervisor, .coordinator].contains(role),
              let uid = authentication.account?.id else { return }
        let key = UUID().uuidString
        activeKey = key
        let db = Firestore.firestore()
        notificationsListener = db.collection("users").document(uid).collection("notifications")
            .whereField("readAt", isEqualTo: NSNull()).addSnapshotListener { snapshot, error in
                let decoded: [AppNotification]?
                if error == nil, let documents = snapshot?.documents {
                    decoded = documents.compactMap { document in
                        guard let item = try? document.data(as: AppNotification.self),
                              item.id == document.documentID, item.recipientID == uid else { return nil }
                        return item
                    }
                } else {
                    decoded = nil
                }
                Task { @MainActor in
                    // Ignore callbacks from an old role/session after sign-out or navigation.
                    guard activeKey == key else { return }
                    unreadNotifications = decoded
                }
            }

        if role == .coordinator {
            registrationsListener = db.collection("industryPartnerRegistrations")
                .whereField("status", isEqualTo: "pending")
                .addSnapshotListener { snapshot, error in
                    let records: [IndustryPartnerRegistration]
                    if error == nil, let documents = snapshot?.documents {
                        records = documents.compactMap { document in
                            guard let item = try? document.data(as: IndustryPartnerRegistration.self),
                                  item.id == document.documentID, item.isReadyForReview else { return nil }
                            return item
                        }
                    } else {
                        records = []
                    }
                    Task { @MainActor in
                        guard activeKey == key else { return }
                        pendingRegistrations = records
                    }
                }
        }
    }

    private func stopObserving() {
        notificationsListener?.remove()
        notificationsListener = nil
        registrationsListener?.remove()
        registrationsListener = nil
        activeKey = nil
        unreadNotifications = nil
        pendingRegistrations = []
    }
}
