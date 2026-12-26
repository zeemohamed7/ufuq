import SwiftUI

/// Each signed-in tab owns one header. Pushed screens keep native back navigation.
struct WorkspaceNavigation<Content: View>: View {
    var onHome: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content.toolbar { WorkspaceToolbar(onHome: onHome) }
        }
    }
}

private struct WorkspaceToolbar: ToolbarContent {
    var onHome: () -> Void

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
        ToolbarItem(placement: .topBarTrailing) {
            NotificationBellLink()
        }
    }
}

enum WorkspacePresentation {
    case root, pushed
}

extension View {
    func workspaceScreenTitle(_ title: String, presentation: WorkspacePresentation) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(presentation == .root ? .large : .inline)
    }
}
