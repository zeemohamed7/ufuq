import SwiftUI

extension EnvironmentValues {
    @Entry var workspaceHomeAction: () -> Void = {}
}

/// Shared workspace header; the same tab-selection action is available to pushed destinations.
struct WorkspaceNavigation<Content: View>: View {
    var onHome: () -> Void
    var showNotifications = true
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content.toolbar { WorkspaceToolbar(onHome: onHome, showNotifications: showNotifications) }
        }
        .environment(\.workspaceHomeAction, onHome)
    }
}

struct WorkspaceToolbar: ToolbarContent {
    var onHome: () -> Void
    var showNotifications = true

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: onHome) {
                Image("UfuqLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 38)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ufuq, Home")
        }
        .sharedBackgroundVisibility(.hidden)
        if showNotifications {
        ToolbarItemGroup(placement: .topBarTrailing) {
            NavigationLink {
                AlertsView()
            } label: {
                Image(systemName: "bell")
                    .font(.title3)
                    .foregroundStyle(UfuqTheme.ink)
                    .frame(width: 44, height: 44)
                    .background(UfuqTheme.surface, in: Circle())
            }
            .accessibilityLabel("Notifications")

        }
        }
    }
}
