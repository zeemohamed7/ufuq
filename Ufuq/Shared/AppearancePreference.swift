import SwiftUI

/// The chosen appearance for the whole app. Stored on this device only.
enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "ufuq.appearance"
    static let defaultValue: AppearancePreference = .system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func summaryLabel(systemScheme: ColorScheme) -> String {
        switch self {
        case .system: systemScheme == .dark ? "System (Dark)" : "System (Light)"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
