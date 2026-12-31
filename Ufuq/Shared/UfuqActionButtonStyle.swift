import SwiftUI

/// Matching geometry for primary and secondary actions; emphasis changes only colour.
struct UfuqActionButtonStyle: ButtonStyle {
    enum Emphasis { case primary, secondary }
    let emphasis: Emphasis
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let primary = emphasis == .primary
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(primary ? UfuqTheme.onAction : UfuqTheme.action)
            .background(primary ? UfuqTheme.action : UfuqTheme.action.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
    }
}

struct ReviewActionPair<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: UfuqTheme.compactSpacing) { content() }
            VStack(spacing: UfuqTheme.compactSpacing) { content() }
        }
    }
}

struct ReviewActionStyle: ButtonStyle {
    let isPrimary: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 6)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(isPrimary ? UfuqTheme.onAction : UfuqTheme.ink)
            .background(isPrimary ? UfuqTheme.action : UfuqTheme.surface.opacity(0.6), in: Capsule())
            .overlay {
                if !isPrimary {
                    Capsule().strokeBorder(UfuqTheme.ink.opacity(0.35), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
    }
}
