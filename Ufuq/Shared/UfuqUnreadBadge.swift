import SwiftUI

struct UfuqUnreadBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.caption2.bold()).monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(Color.red, in: Capsule())
            .fixedSize()
            .accessibilityLabel("\(count) unread messages")
    }
}
