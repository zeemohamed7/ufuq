import SwiftUI

struct UfuqTextArea: View {
    let label: String
    let prompt: String
    @Binding var text: String
    let focus: FocusState<Bool>.Binding

    var optional = false

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            HStack(spacing: 5) {
                Text(label).font(.subheadline.bold())
                if optional { Text("Optional").font(.caption).foregroundStyle(UfuqTheme.secondaryText) }
                Spacer()
                Button("Done") { focus.wrappedValue = false }
                    .frame(minWidth: 44, minHeight: 44)
                    .opacity(focus.wrappedValue ? 1 : 0)
                    .disabled(!focus.wrappedValue)
                    .accessibilityHidden(!focus.wrappedValue)
            }
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(UfuqTheme.secondaryText), axis: .vertical)
                .textFieldStyle(.plain)
                .focused(focus)
                .accessibilityLabel(label)
                .lineLimit((optional ? 3 : 5)...10)
                .tint(UfuqTheme.action)
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: optional ? 96 : 120, alignment: .topLeading)
                .background(UfuqTheme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        .strokeBorder(focus.wrappedValue ? UfuqTheme.action : UfuqTheme.ink.opacity(0.4),
                                      lineWidth: focus.wrappedValue ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .onTapGesture { focus.wrappedValue = true }
        }
    }
}
