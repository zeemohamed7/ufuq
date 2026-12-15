import SwiftUI
import UfuqModels

struct AlertsView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account, authentication.role == .student {
            StudentNotificationsView(account: account).id(account.id)
        } else {
            FeaturePlaceholder(title: "Notifications", symbol: "bell",
                message: "Notifications for this role are not available yet.")
        }
    }
}

private struct StudentNotificationsView: View {
    @State private var store: NotificationsViewModel

    init(account: UserAccount) {
        _store = State(initialValue: NotificationsViewModel(account: account))
    }

    var body: some View {
        WorkspacePage(title: "Notifications") {
            if store.loading { ProgressView("Loading notifications…") }
            if let error = store.errorMessage {
                UfuqCard {
                    Label("Notification Update Problem", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry") { Task { await store.load() } }.frame(minHeight: 44)
                }
            } else if !store.loading && store.items.isEmpty {
                ContentUnavailableView("No Notifications Yet", systemImage: "bell",
                    description: Text("Updates to your applications will appear here."))
            }
            ForEach(store.items) { notification in
                NavigationLink {
                    notificationDestination(notification)
                        .task { await store.markRead(notification) }
                } label: {
                    UfuqCard {
                        HStack(alignment: .firstTextBaseline) {
                            Text(notification.title).font(.headline)
                            Spacer(minLength: 0)
                            if notification.readAt == nil {
                                Label("Unread", systemImage: "circle.fill")
                                    .font(.caption2).foregroundStyle(UfuqTheme.action)
                            }
                        }
                        Text(notification.message).font(.subheadline).foregroundStyle(.secondary)
                        Text(notification.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityValue(notification.readAt == nil ? "Unread" : "Read")
            }
            if store.canLoadMore {
                Button("Load earlier notifications") { Task { await store.load(reset: false) } }
                    .buttonStyle(WorkspaceActionStyle()).disabled(store.loading)
            }
        }
        .task { await store.load() }
        .refreshable { await store.load() }
    }

    @ViewBuilder
    private func notificationDestination(_ item: AppNotification) -> some View {
        if item.destination == .application {
            StudentApplicationStatusDestination(account: store.account, applicationID: item.recordID)
        } else {
            ContentUnavailableView("Destination Unavailable", systemImage: "bell",
                description: Text("This notification's destination is not connected yet."))
        }
    }
}
