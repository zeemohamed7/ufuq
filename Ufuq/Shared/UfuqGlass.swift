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

    var body: some View {
        ConfirmationCard(title: title, symbol: "checkmark.circle.fill") {
            Text(message)
        } actions: {
            Button(actionTitle, action: action).buttonStyle(UfuqPrimaryButtonStyle())
        }
    }
}

private struct ConfirmationCard<Message: View, Actions: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let message: Message
    @ViewBuilder let actions: Actions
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
            HStack(spacing: UfuqTheme.contentSpacing) {
                Image(systemName: symbol)
                    .font(.title2).foregroundStyle(UfuqTheme.action)
                    .frame(width: 44, height: 44)
                    .background(UfuqTheme.action.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            }
            message.font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: UfuqTheme.compactSpacing) { actions }
                .padding(.top, UfuqTheme.compactSpacing)
        }
        .foregroundStyle(UfuqTheme.ink)
        .padding(UfuqTheme.spacing)
        .frame(maxWidth: 360, alignment: .leading)
        .ufuqGlass()
    }
}

private struct ConfirmationActionStyle: PrimitiveButtonStyle {
    let close: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        let destructive = configuration.role == .destructive
        Button(role: configuration.role) {
            // Some actions read the pending selection that dismissal clears.
            configuration.trigger()
            close()
        } label: {
            configuration.label
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, UfuqTheme.contentSpacing)
                .padding(.vertical, UfuqTheme.contentSpacing)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(destructive ? UfuqTheme.destructive : UfuqTheme.onAction)
                .background(destructive ? UfuqTheme.destructive.opacity(0.12) : UfuqTheme.action,
                            in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
        }
        .buttonStyle(.plain)
    }
}

extension View {
    func ufuqConfirmation<Actions: View, Message: View>(
        _ title: String, isPresented: Binding<Bool>,
        cancelTitle: String = "Cancel", onCancel: @escaping () -> Void = {},
        @ViewBuilder actions: @escaping () -> Actions,
        @ViewBuilder message: @escaping () -> Message = { EmptyView() }
    ) -> some View {
        let cancel = {
            onCancel()
            isPresented.wrappedValue = false
        }
        return fullScreenCover(isPresented: isPresented) {
            ConfirmationCard(title: title, symbol: "questionmark.circle.fill", message: message) {
                actions().buttonStyle(ConfirmationActionStyle { isPresented.wrappedValue = false })
                Button(cancelTitle, role: .cancel, action: cancel)
                    .buttonStyle(DirectoryGlassButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .accessibilityAction(.escape, cancel)
            .interactiveDismissDisabled()
            .presentationBackground(.clear)
        }
    }

    func ufuqConfirmation<Item, Actions: View, Message: View>(
        _ title: String, isPresented: Binding<Bool>, presenting item: Item?,
        @ViewBuilder actions: @escaping (Item) -> Actions,
        @ViewBuilder message: @escaping (Item) -> Message
    ) -> some View {
        ufuqConfirmation(title, isPresented: isPresented) {
            if let item { actions(item) }
        } message: {
            if let item { message(item) }
        }
    }
}
