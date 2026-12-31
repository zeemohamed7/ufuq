import SwiftUI

struct UfuqDashboardKPIGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption2) private var minimumCardWidth: CGFloat = 76
    var twoColumns = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        UfuqDashboardKPIGridLayout(forceTwoColumns: twoColumns || dynamicTypeSize.isAccessibilitySize,
                                   minimumCardWidth: minimumCardWidth,
                                   spacing: twoColumns ? 10 : UfuqTheme.compactSpacing) {
            content()
        }
    }
}

private struct UfuqDashboardKPIGridLayout: Layout {
    let forceTwoColumns: Bool
    let minimumCardWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let metrics = metrics(proposal: proposal, subviews: subviews)
        return CGSize(width: metrics.width, height: metrics.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let metrics = metrics(proposal: ProposedViewSize(width: bounds.width, height: nil), subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            let column = index % metrics.columns
            let row = index / metrics.columns
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(column) * (metrics.cellWidth + spacing),
                            y: bounds.minY + CGFloat(row) * (metrics.cellHeight + spacing)),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: metrics.cellWidth, height: metrics.cellHeight)
            )
        }
    }

    private func metrics(proposal: ProposedViewSize, subviews: Subviews)
        -> (width: CGFloat, height: CGFloat, columns: Int, cellWidth: CGFloat, cellHeight: CGFloat) {
        guard !subviews.isEmpty else { return (0, 0, 1, 0, 0) }
        let idealWidth = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
            ?? idealWidth * CGFloat(subviews.count) + spacing * CGFloat(subviews.count - 1)
        // All four-card dashboards switch rows at the same width regardless of label length.
        let requiredWidth = subviews.count == 4 ? minimumCardWidth : idealWidth
        let fourColumnsFit = requiredWidth * 4 + spacing * 3 <= width
        let columns = min(subviews.count, forceTwoColumns || !fourColumnsFit ? 2 : 4)
        let cellWidth = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let cellHeight = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
        }.max() ?? 0
        let rows = (subviews.count + columns - 1) / columns
        return (width, cellHeight * CGFloat(rows) + spacing * CGFloat(rows - 1),
                columns, cellWidth, cellHeight)
    }
}

struct UfuqDashboardKPICard: View {
    let title: String
    var symbol: String? = nil
    let value: String
    var color: Color = UfuqTheme.action
    var singleLineTitle = false

    var body: some View {
        Group {
            if let symbol {
                iconCard(symbol)
            } else {
                summaryCard
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value == "…" ? "Loading" : value == "—" ? "Unavailable" : value)
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shown = false

    @ViewBuilder private var number: some View {
        if let n = Int(value) {
            RisingCount(reduced || shown ? n : 0)
                .animation(reduced ? nil : .easeOut(duration: 0.55), value: shown ? n : 0)
                .onAppear { shown = true }
        } else { Text(value) }
    }

    private func iconCard(_ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
            number
                .font(.title2.bold())
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(color)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(UfuqTheme.secondaryText)
                .lineLimit(singleLineTitle ? 1 : 2)
                .allowsTightening(singleLineTitle)
                .minimumScaleFactor(singleLineTitle ? 0.8 : 1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(UfuqTheme.compactSpacing)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: 76)
        .ufuqGlass(radius: UfuqTheme.controlRadius, tint: color.opacity(0.08), interactive: true)
    }

    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14
    @ScaledMetric(relativeTo: .title2) private var valueSize: CGFloat = 24

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: labelSize))
                .foregroundStyle(UfuqTheme.ink.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
            number
                .font(.system(size: valueSize, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(color)
        }
        .padding(17)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22).strokeBorder(UfuqTheme.ink.opacity(0.21))
        }
    }
}
