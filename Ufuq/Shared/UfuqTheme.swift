import SwiftUI

// Semantic tokens shared by every feature. Values follow the design document.
enum UfuqTheme {
    static let background = adaptive(light: 0xF5F3EF, dark: 0x060914)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x10182B)
    static let ink = adaptive(light: 0x172442, dark: 0xF1F4FF)
    static let accent = adaptive(light: 0xB69CFF, dark: 0x8B5CF6)
    // Functional purple is darker on light surfaces than the decorative brand accent.
    static let action = adaptive(light: 0x6635B5, dark: 0xC4ADFF)
    static let destructive = adaptive(light: 0xB42318, dark: 0xFF8A80)
    static let onAction = adaptive(light: 0xFFFFFF, dark: 0x172442)
    static let border = ink.opacity(0.12)
    static let compactSpacing: CGFloat = 8
    static let contentSpacing: CGFloat = 12
    static let controlRadius: CGFloat = 12
    // Functional colors must remain readable on both solid and glass surfaces.
    static let secondaryText = adaptive(light: 0x526077, dark: 0xBCC5D9)
    // Paired with at least 70% surface behind text on dashboard glass.
    static let glassCaption = adaptive(light: 0x283552, dark: 0xE2E7F4)
    static let gold = adaptive(light: 0x795000, dark: 0xF3C969)
    // Decorative artwork only; functional gold text uses the contrasting token above.
    static let decorativeGold = adaptive(light: 0xE7B53E, dark: 0xF3C969)
    static let success = adaptive(light: 0x17633F, dark: 0x83D9AA)
    static let info = adaptive(light: 0x00637D, dark: 0x75D5FF)
    static let spacing: CGFloat = 20
    static let radius: CGFloat = 24

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255)/255,
                           green: CGFloat((hex >> 8) & 255)/255,
                           blue: CGFloat(hex & 255)/255, alpha: 1)
        })
    }
}

/// Shared dashboard artwork, anchored to the screen behind scrolling content.
struct WorkspaceBackground: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                UfuqTheme.background
                Image("WorkspaceViolet").resizable().frame(width: 600, height: 600).blur(radius: 85)
                    .position(x: geometry.size.width * 0.84, y: 225)
                Image("WorkspaceHorizon").resizable().frame(width: 420, height: 390).blur(radius: 80)
                    .position(x: 40, y: 695)
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct UfuqCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(UfuqTheme.spacing)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .foregroundStyle(UfuqTheme.ink)
    }
}

struct FeaturePlaceholder: View {
    let title: String
    let symbol: String
    let message: String
    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .background { WorkspaceBackground() }
            .navigationTitle(title)
    }
}

/// Shared primary action with stable hit area and optional, restrained press feedback.
struct UfuqPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.vertical, UfuqTheme.contentSpacing)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(isEnabled ? UfuqTheme.onAction : UfuqTheme.ink.opacity(0.65))
            .background(isEnabled ? UfuqTheme.action : UfuqTheme.ink.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
    }
}

struct WorkspaceRow: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol)
                .font(.headline).foregroundStyle(UfuqTheme.action)
                .frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text(title).font(.headline).foregroundStyle(UfuqTheme.ink)
                Text(subtitle).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, UfuqTheme.contentSpacing)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}


/// A consistent outlined destructive action for application lists and details.
struct UfuqDestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.vertical, UfuqTheme.contentSpacing)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(UfuqTheme.destructive.opacity(isEnabled ? 1 : 0.5))
            .background {
                Capsule().fill(UfuqTheme.destructive.opacity(configuration.isPressed ? 0.08 : 0))
            }
            .overlay {
                Capsule().strokeBorder(UfuqTheme.destructive.opacity(isEnabled ? 1 : 0.5), lineWidth: 1)
            }
            .contentShape(Capsule())
    }
}
