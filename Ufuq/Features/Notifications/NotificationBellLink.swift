import FirebaseFirestore
import SwiftUI
import UfuqModels

/// Read-only listener for the signed-in user's unread notifications.
struct NotificationBellLink: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var unreadCount: Int?
    @State private var listener: ListenerRegistration?
    @State private var activeKey: String?

    private var sessionKey: String {
        "\(authentication.account?.id ?? ""):\(authentication.role?.rawValue ?? "")"
    }

    var body: some View {
        NavigationLink { AlertsView() } label: {
            Image(systemName: "bell")
                .font(.title3).foregroundStyle(UfuqTheme.ink)
                .frame(width: 44, height: 44)
                .background(UfuqTheme.surface, in: Circle())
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
        guard let role = authentication.role, [.student, .industryPartner, .supervisor].contains(role),
              let uid = authentication.account?.id else { return }
        let key = UUID().uuidString
        activeKey = key
        listener = Firestore.firestore().collection("users").document(uid).collection("notifications")
            .whereField("readAt", isEqualTo: NSNull()).addSnapshotListener { snapshot, error in
                let count = error == nil ? snapshot?.documents.count : nil
                Task { @MainActor in
                    // Ignore callbacks from an old role/session after sign-out or navigation.
                    guard activeKey == key else { return }
                    unreadCount = count
                }
            }
    }

    private func stopObserving() {
        listener?.remove()
        listener = nil
        activeKey = nil
        unreadCount = nil
    }
}
