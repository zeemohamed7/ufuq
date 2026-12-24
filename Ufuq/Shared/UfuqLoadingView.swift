import SwiftUI

/// Centers a standalone loading state within the available section width.
/// Inline button spinners and determinate progress bars keep their own layout.
struct UfuqLoadingView: View {
    var message: String?

    init(_ message: String? = nil) {
        self.message = message
    }

    var body: some View {
        VStack(spacing: UfuqTheme.compactSpacing) {
            ProgressView().progressViewStyle(.circular)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
    }
}
