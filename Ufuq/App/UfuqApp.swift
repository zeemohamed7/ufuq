import SwiftUI

@main
struct UfuqApp: App {
    @State private var session = DemoSession()
    @State private var showingSplash = true

    init() {
        FirebaseBootstrap.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if showingSplash {
                    SplashView { showingSplash = false }
                } else if session.role != nil {
                    AppTabs()
                } else {
                    DemoWelcomeView()
                }
            }
            .environment(session)
            .tint(UfuqTheme.accent)
        }
    }
}
