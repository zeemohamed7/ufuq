import SwiftUI
import UIKit

@main
struct UfuqApp: App {
    @UIApplicationDelegateAdaptor(UfuqAppDelegate.self) private var appDelegate
    @State private var authentication = AuthenticatedSession()
    @State private var widgetRouter = WidgetNavigationRouter()
    @State private var showingSplash = true
    @State private var restoringSession = true
    @AppStorage(AppearancePreference.storageKey) private var appearanceRawValue = AppearancePreference.defaultValue.rawValue
    init() {
        FirebaseBootstrap.configure()
        SystemNotificationService.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if showingSplash || restoringSession {
                    SplashView(isRestoring: restoringSession) { showingSplash = false }
                        .task {
                            await authentication.restore()
                            guard !Task.isCancelled else { return }
                            if authentication.errorMessage != nil {
                                do { try await Task.sleep(for: .seconds(1)) }
                                catch { return }
                                await authentication.restore()
                            }
                            guard !Task.isCancelled else { return }
                            restoringSession = false
                        }
                } else if authentication.role != nil {
                    AppTabs()
                } else if authentication.partnerOnboarding {
                    PartnerOnboardingView()
                } else {
                    SignInView()
                }
            }
            .background {
                KeyboardDismissalInstaller()
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .environment(authentication)
            .environment(widgetRouter)
            .environment(SystemNotificationService.shared)
            .tint(UfuqTheme.action)
            .preferredColorScheme(AppearancePreference(rawValue: appearanceRawValue)?.colorScheme)
            .onOpenURL { url in
                widgetRouter.open(url)
            }
        }
    }
}

/// Supplies UIKit lifecycle integration for Firebase in the SwiftUI app.
@MainActor
final class UfuqAppDelegate: NSObject, UIApplicationDelegate {}
