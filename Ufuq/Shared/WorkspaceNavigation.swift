import SwiftUI

/// Each signed-in tab owns one header. Pushed screens keep native back navigation.
struct WorkspaceNavigation<Content: View>: View {
    var onHome: () -> Void
    var showsNotifications = true
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content.toolbar { WorkspaceToolbar(onHome: onHome, showsNotifications: showsNotifications) }
        }
    }
}

private struct WorkspaceToolbar: ToolbarContent {
    var onHome: () -> Void
    var showsNotifications: Bool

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
        if showsNotifications {
            ToolbarItem(placement: .topBarTrailing) {
                NotificationBellLink()
            }
            .sharedBackgroundVisibility(.hidden)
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

/// The greeting scrolls away with the dashboard. The compact title identifies the tab.
struct DashboardPage<Header: View, Content: View>: View {
    @Environment(AuthenticatedSession.self) private var session
    @State private var greetingVisible = true
    let inset: CGFloat
    let loading: Bool
    let header: (String) -> Header
    let content: Content

    init(inset: CGFloat = UfuqTheme.spacing, loading: Bool = false,
         @ViewBuilder header: @escaping (String) -> Header = { Text($0).font(.largeTitle.bold()) },
         @ViewBuilder content: () -> Content) {
        self.inset = inset
        self.loading = loading
        self.header = header
        self.content = content()
    }

    private var greeting: String {
        let parts = session.account?.displayName.split(whereSeparator: \.isWhitespace) ?? []
        guard let first = parts.first, !first.contains("@") else { return "Home" }
        let prefix = first.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if ["dr", "prof", "eng", "mr", "mrs", "ms"].contains(prefix),
           let name = parts.dropFirst().first, !name.contains("@") {
            return "Hi, \(first) \(name)"
        }
        return "Hi, \(first)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                header(greeting)
                    .accessibilityAddTraits(.isHeader)
                    .onScrollVisibilityChange(threshold: 0.15) { greetingVisible = $0 }
                if loading {
                    UfuqPageLoadingView("Loading your dashboard…")
                } else {
                    content
                }
            }
            .padding(.horizontal, inset)
            .padding(.vertical, 16)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background {
            WorkspaceBackground().ignoresSafeArea()
            if session.role == .student { OrbitSky() }
        }
        .foregroundStyle(UfuqTheme.ink)
        .navigationTitle(greetingVisible ? "" : "Home")
        .navigationBarTitleDisplayMode(.inline)
    }
}
