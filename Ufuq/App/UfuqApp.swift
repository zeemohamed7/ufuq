import SwiftUI

@main
struct UfuqApp: App {
    @State private var session = DemoSession()
    @State private var authentication = AuthenticatedSession()
    @State private var showingSplash = true

    init() {
        FirebaseBootstrap.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if showingSplash {
                    SplashView { showingSplash = false }
                } else if authentication.role != nil || session.role != nil {
                    AppTabs()
                } else {
                    SignInView()
                }
            }
            .environment(session)
            .environment(authentication)
            .tint(UfuqTheme.action)
        }
    }
}
