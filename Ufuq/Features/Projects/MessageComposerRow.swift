import SwiftUI

struct MessageComposerRow<Field: View>: View {
    let sending: Bool
    let canSend: Bool
    let send: () -> Void
    @ViewBuilder let field: () -> Field

    var body: some View {
        HStack(alignment: .bottom, spacing: UfuqTheme.compactSpacing) {
            field()
            Button(action: send) {
                Group {
                    if sending {
                        ProgressView().tint(UfuqTheme.onAction)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.headline.weight(.bold))
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: 44, height: 44)
                .foregroundStyle(UfuqTheme.onAction)
                .background(UfuqTheme.action, in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .opacity(canSend ? 1 : 0.48)
            .accessibilityLabel(sending ? "Sending message" : "Send message")
        }
        .padding(6)
        .ufuqGlass(radius: 28)
    }
}
