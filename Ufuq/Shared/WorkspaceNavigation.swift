import SwiftUI

/// Shared workspace header: brand on the left, notifications and profile on the right.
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

                        NavigationLink {
                            ProfileView()
                        } label: {
                            Text("NA")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(Color(red: 0.45, green: 0.29, blue: 0.81), in: Circle())
                        }
                        .accessibilityLabel("Profile")
                    }
                }
        }
    }
}
