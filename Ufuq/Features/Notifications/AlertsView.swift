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

    init(account: UserAccount, role: UserRole) {
        self.role = role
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
                    description: Text(role == .student ? "Updates to your applications will appear here." : "Student responses to your offers will appear here."))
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
