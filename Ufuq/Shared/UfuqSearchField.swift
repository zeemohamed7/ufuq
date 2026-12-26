import SwiftUI

struct UfuqSearchField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: UfuqTheme.compactSpacing) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(title).foregroundStyle(UfuqTheme.secondaryText))
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .accessibilityLabel(title)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(UfuqTheme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .ufuqGlass(radius: 16)
    }
}
