import FirebaseFirestore
import SwiftUI
import UfuqModels

/// Read-only listener for the signed-in user's unread notifications across all roles.
struct NotificationBellLink: View {
    var diameter: CGFloat = 44
    var iconFont: Font = .title3
    var showsFilledSurface: Bool = true

    @Environment(AuthenticatedSession.self) private var authentication
    @AppStorage(NotificationPreferenceCategory.clpDeadlines.storageKey) private var clpDeadlines = true
    @AppStorage(NotificationPreferenceCategory.supervisorFeedback.storageKey) private var supervisorFeedback = true
    @AppStorage(NotificationPreferenceCategory.applications.storageKey) private var applications = true
    @AppStorage(NotificationPreferenceCategory.recommendations.storageKey) private var recommendations = true
    @AppStorage(NotificationPreferenceCategory.partnerRegistrations.storageKey) private var partnerRegistrations = true
    @AppStorage(NotificationPreferenceCategory.meetings.storageKey) private var meetings = true
    @AppStorage(PartnerRegistrationAlertState.storageKey) private var seenPartnerRegistrations = ""

    @State private var unreadNotifications: [AppNotification]?
    @State private var pendingRegistrations: [IndustryPartnerRegistration] = []
    @State private var notificationsListener: ListenerRegistration?
    @State private var registrationsListener: ListenerRegistration?
    @State private var activeKey: String?

    private var sessionKey: String {
        "\(authentication.account?.id ?? ""):\(authentication.role?.rawValue ?? "")"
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

    private var unreadCount: Int? {
        guard let unreadNotifications else {
            guard authentication.role == .coordinator, preferenceFilter.allowsPartnerRegistrations else { return nil }
            let count = unseenRegistrationCount
            return count > 0 ? count : nil
        }
        let filteredPersonal = unreadNotifications.filter { preferenceFilter.allows($0) }.count
        let filteredRegistrations = (authentication.role == .coordinator && preferenceFilter.allowsPartnerRegistrations)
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
                .font(iconFont)
                .foregroundStyle(UfuqTheme.ink)
                .frame(width: diameter, height: diameter)
                .background {
                    if showsFilledSurface {
                        Circle().fill(UfuqTheme.surface)
                    }
                }
                .overlay {
                    if !showsFilledSurface {
                        Circle().stroke(UfuqTheme.action.opacity(0.3), lineWidth: 1.5)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let unreadCount, unreadCount > 0 {
                        Text(unreadCount > 99 ? "99+" : String(unreadCount))
                            .font(.caption2.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(UfuqTheme.onAction)
                            .padding(4).background(UfuqTheme.action, in: Capsule())
                            .accessibilityHidden(true)
                    }
                }
        }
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
                                  item.id == document.documentID else { return nil }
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
