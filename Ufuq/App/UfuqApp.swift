import SwiftUI

@main
struct UfuqApp: App {
    @State private var session = DemoSession()

    var body: some Scene {
        WindowGroup {
            Group {
                if session.role != nil {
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
