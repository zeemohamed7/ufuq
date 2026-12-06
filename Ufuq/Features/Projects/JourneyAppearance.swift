import SwiftUI
import CoreText

/// Frame-specific Figma tokens; other app screens keep their existing theme.
@MainActor
enum JourneyAppearance {
    static let muted = Color("JourneyMuted")
    static let accent = Color("JourneyAccent")
    static let border = Color("JourneyBorder")

    private static let registerFont: Void = {
        if let url = Bundle.main.url(forResource: "Inter", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static func font(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle) -> Font {
        _ = registerFont
        return .custom("Inter-Regular", size: size, relativeTo: style).weight(weight)
    }
}
