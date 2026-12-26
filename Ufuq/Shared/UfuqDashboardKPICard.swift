import SwiftUI

struct UfuqDashboardKPIGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption2) private var minimumCardWidth: CGFloat = 76
    @ViewBuilder var content: () -> Content

    var body: some View {
        UfuqDashboardKPIGridLayout(forceTwoColumns: dynamicTypeSize.isAccessibilitySize,
                                   minimumCardWidth: minimumCardWidth) {
            content()
        }
    }
}

private struct UfuqDashboardKPIGridLayout: Layout {
    let forceTwoColumns: Bool
    let minimumCardWidth: CGFloat
    private let spacing = UfuqTheme.compactSpacing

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
    let symbol: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(UfuqTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(UfuqTheme.compactSpacing)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: 76)
        .ufuqGlass(radius: UfuqTheme.controlRadius, tint: color.opacity(0.08), interactive: true)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value == "…" ? "Loading" : value == "—" ? "Unavailable" : value)
    }
}
