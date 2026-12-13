import SwiftUI

@main
struct UfuqApp: App {
    @State private var authentication = AuthenticatedSession()
    @State private var showingSplash = true
    @AppStorage(AppearancePreference.storageKey) private var appearanceRawValue = AppearancePreference.defaultValue.rawValue
    init() {
        FirebaseBootstrap.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if showingSplash {
                    SplashView { showingSplash = false }
                } else if authentication.role != nil {
                    AppTabs()
                } else if authentication.partnerOnboarding {
                    PartnerOnboardingView()
                } else {
                    SignInView()
                }
            }
            .task { await authentication.restore() }
            .environment(authentication)
            .tint(UfuqTheme.action)
<<<<<<< HEAD
            .task {
                await authentication.restore()
            }
=======
            .preferredColorScheme(AppearancePreference(rawValue: appearanceRawValue)?.colorScheme)
>>>>>>> main
        }
    }
}
