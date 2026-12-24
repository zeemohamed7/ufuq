import SwiftUI

extension EnvironmentValues {
    @Entry var workspaceHomeAction: () -> Void = {}
}

/// Shared workspace header; the same tab-selection action is available to pushed destinations.
struct WorkspaceNavigation<Content: View>: View {
    var onHome: () -> Void
    var showNotifications = true
    var showBranding = true
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content.toolbar {
                if showBranding { WorkspaceToolbar(onHome: onHome, showNotifications: showNotifications) }
            }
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
                NotificationBellLink()
            }
        }
    }
}

enum WorkspacePresentation {
    case root, pushed
}

private struct WorkspaceScreenTitle: ViewModifier {
    let title: String
    let presentation: WorkspacePresentation
    @Environment(\.workspaceHomeAction) private var onHome

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(presentation == .root ? .large : .inline)
            .toolbar {
                if presentation == .root {
                    WorkspaceToolbar(onHome: onHome)
                }
            }
    }
}

extension View {
    func workspaceScreenTitle(_ title: String, presentation: WorkspacePresentation) -> some View {
        modifier(WorkspaceScreenTitle(title: title, presentation: presentation))
    }
}
