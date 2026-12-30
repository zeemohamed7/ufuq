import SwiftUI

extension View {
    func glassControl(selected: Bool = false, radius: CGFloat = UfuqTheme.controlRadius) -> some View {
        ufuqGlass(radius: radius, tint: selected ? UfuqTheme.action.opacity(0.18) : nil, interactive: true)
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(UfuqTheme.action.opacity(0.65))
                        .allowsHitTesting(false)
                }
            }
    }

    func ufuqGlass(radius: CGFloat = UfuqTheme.radius, tint: Color? = nil,
                   interactive: Bool = false) -> some View {
        modifier(UfuqGlass(radius: radius, tint: tint, interactive: interactive))
    }
}

private struct UfuqGlass: ViewModifier {
    let radius: CGFloat
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let opaque = reduceTransparency || contrast == .increased
        let highlight = scheme == .dark ? Color.white : UfuqTheme.action
        let glass = Glass.regular.tint(tint ?? UfuqTheme.accent.opacity(0.06)).interactive(interactive && !reduceMotion)
        content
            .background(opaque ? UfuqTheme.surface : Color.clear, in: shape)
            .glassEffect(opaque ? .identity : glass, in: shape)
            .overlay {
                Group {
                    if opaque {
                        shape.strokeBorder(UfuqTheme.ink.opacity(contrast == .increased ? 0.55 : 0.18))
                    } else {
                        shape.strokeBorder(LinearGradient(
                            colors: [highlight.opacity(0.32), UfuqTheme.action.opacity(0.08), UfuqTheme.action.opacity(0.32)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }.allowsHitTesting(false)
            }
            .shadow(color: opaque ? .clear : Color.black.opacity(scheme == .dark ? 0.16 : 0.07),
                    radius: 8, y: 4)
    }
}

struct UfuqGlassCard<Content: View>: View {
    var surfaceOpacity: Double = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(UfuqTheme.spacing)
            .background(UfuqTheme.surface.opacity(surfaceOpacity), in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .ufuqGlass()
            .foregroundStyle(UfuqTheme.ink)
    }
}

/// Shared success confirmation, matching card surfaces across the app.
struct UfuqConfirmationOverlay: View {
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color.black.opacity(scheme == .dark ? 0.58 : 0.35)
                .ignoresSafeArea().accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                card.fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    card.frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.vertical, 24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Text(message).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button(actionTitle, action: action)
                .buttonStyle(UfuqPrimaryButtonStyle())
                .padding(.top, UfuqTheme.compactSpacing)
        }
        .foregroundStyle(UfuqTheme.ink)
        .padding(UfuqTheme.spacing)
        .frame(maxWidth: 360, alignment: .leading)
        .ufuqGlass()
    }
}
