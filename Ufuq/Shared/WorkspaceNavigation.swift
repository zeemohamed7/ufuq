import SwiftUI

/// Shared workspace header: brand on the left, notifications on the right; Profile lives in the bottom tabs.
struct WorkspaceNavigation<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Image("UfuqLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 56, height: 38)
                            .accessibilityLabel("Ufuq")
                    }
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
