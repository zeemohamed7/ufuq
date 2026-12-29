import SwiftUI

/// A decorative perforation between the two parts of a journey ticket.
struct JourneyTicketDivider: View {
    var verticalPadding: CGFloat = 8
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(UfuqTheme.action.opacity(0.15)).frame(width: 10, height: 10)
            Rectangle()
                .fill(UfuqTheme.action.opacity(0.3))
                .frame(height: 1)
                .mask {
                    GeometryReader { geometry in
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 0.5))
                            path.addLine(to: CGPoint(x: geometry.size.width, y: 0.5))
                        }.stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
            Circle().fill(UfuqTheme.action.opacity(0.15)).frame(width: 10, height: 10)
        }
        .padding(.vertical, verticalPadding)
        .accessibilityHidden(true)
    }
}
