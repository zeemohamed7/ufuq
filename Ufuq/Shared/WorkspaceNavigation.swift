import SwiftUI

/// Shared workspace header: brand on the left, notifications on the right; Profile lives in the bottom tabs.
struct WorkspaceNavigation<Content: View>: View {
    var onHome: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content
                .toolbar {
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
}
