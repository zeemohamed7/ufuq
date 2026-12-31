import SwiftUI

struct UfuqUnreadBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shown = false
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.caption2.bold()).monospacedDigit()
            .foregroundStyle(UfuqTheme.onAction)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(UfuqTheme.destructive, in: Capsule())
            .fixedSize()
            .scaleEffect(shown || reduced ? 1 : 0.55)
            .animation(reduced ? nil : .bouncy(duration: 0.35), value: shown)
            .onAppear { shown = true }
            .contentTransition(.numericText())
            .animation(reduced ? nil : .snappy, value: count)
            .accessibilityLabel("\(count) unread messages")
    }
}
