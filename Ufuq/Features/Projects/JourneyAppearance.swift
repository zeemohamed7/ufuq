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

/// Keeps decorative planet motion inside its layout bounds and pauses off-screen.
struct JourneyPlanetArtwork: View {
    let asset: String
    var phase: Double = 0
    var showsOrbit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false

    private var paused: Bool { reduceMotion || scenePhase != .active || !visible }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { context in
            let time = paused ? 0 : context.date.timeIntervalSinceReferenceDate + phase
            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)
                ZStack {
                    if showsOrbit {
                        Ellipse()
                            .stroke(UfuqTheme.action.opacity(0.5),
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 4],
                                                       dashPhase: time.truncatingRemainder(dividingBy: 7)))
                            .frame(width: side * 0.93, height: side * 0.45)
                            .rotationEffect(.degrees(-30 + sin(time / 12) * 6))
                    }
                    Image(asset)
                        .resizable().scaledToFit()
                        .frame(width: side * (showsOrbit ? 0.86 : 1),
                               height: side * (showsOrbit ? 0.86 : 1))
                        .offset(y: sin(time * .pi / 4) * min(3, side * 0.04))
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .accessibilityHidden(true)
    }
}
