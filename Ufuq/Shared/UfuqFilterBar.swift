import SwiftUI

/// One glass surface for the group. The selected segment moves inside it.
struct UfuqFilterBar<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    let symbol: (Value) -> String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Namespace private var indicator

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { segments(.inline) }.filterSurface(radius: 100)
            HStack(spacing: 0) { segments(.compact) }.filterSurface(radius: 100)
            VStack(spacing: 2) { segments(.vertical) }.filterSurface(radius: 26)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private enum Layout { case inline, compact, vertical }

    private var selectionColor: Color {
        if opaque || contrast == .increased { return UfuqTheme.action }
        return scheme == .dark ? .white.opacity(0.21) : .white.opacity(0.85)
    }

    private func segments(_ layout: Layout) -> some View {
        ForEach(options, id: \.self) { value in
            let selected = selection == value
            Button {
                selection = value
            } label: {
                let stack = layout == .compact
                    ? AnyLayout(VStackLayout(spacing: 3))
                    : AnyLayout(HStackLayout(spacing: 6))
                stack {
                    Image(systemName: symbol(value))
                        .font(.body)
                        .foregroundStyle(selected && (opaque || contrast == .increased)
                                         ? UfuqTheme.onAction : UfuqTheme.ink)
                        .accessibilityHidden(true)
                    Text(title(value))
                        .font(layout == .compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                        .monospacedDigit()
                }
                .fixedSize(horizontal: layout != .vertical, vertical: true)
                .foregroundStyle(selected && (opaque || contrast == .increased) ? UfuqTheme.onAction : UfuqTheme.ink)
                .padding(.horizontal, layout == .compact ? 5 : 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        Capsule().fill(selectionColor)
                            .matchedGeometryEffect(id: layout, in: indicator)
                    }
                }
                .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: selection)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

private extension View {
    func filterSurface(radius: CGFloat) -> some View {
        padding(4).ufuqGlass(radius: radius, tint: UfuqTheme.accent.opacity(0.12))
    }
}

struct UfuqFilterChip: View {
    let label: String
    let value: String?
    let fallback: String

    var body: some View {
        HStack(spacing: 6) {
            Text(value ?? fallback).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: 210).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.down").font(.caption2).accessibilityHidden(true)
        }
        .font(.subheadline)
        .foregroundStyle(value == nil ? UfuqTheme.ink : UfuqTheme.action)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .glassControl(selected: value != nil)
        .accessibilityLabel("\(label), \(value ?? fallback)")
    }
}


/// All dropdown filters share the same label, glass surface and menu behavior.
struct UfuqFilterMenu<Content: View>: View {
    let label: String
    let value: String?
    let fallback: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu(content: content) {
            UfuqFilterChip(label: label, value: value, fallback: fallback)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

/// Keep chip spacing, scrolling and glass shadows consistent across screens.
struct UfuqFilterRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: UfuqTheme.compactSpacing, content: content)
                .fixedSize(horizontal: true, vertical: false)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollClipDisabled()
    }
}

struct UfuqFilterIcon: View {
    let symbol: String
    var selected = false
    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(selected ? UfuqTheme.action : UfuqTheme.ink)
            .frame(width: 52, height: 52)
            .glassControl(selected: selected, radius: 16)
    }
}
