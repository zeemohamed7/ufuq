import SwiftUI

struct UfuqSearchField: View {
    let title: String
    @Binding var text: String
    var focus: FocusState<Bool>.Binding? = nil
    @FocusState private var localFocus: Bool

    var body: some View {
        HStack(spacing: UfuqTheme.compactSpacing) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(title).foregroundStyle(UfuqTheme.secondaryText))
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused(focus ?? $localFocus)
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
        .font(.body)
        .foregroundStyle(UfuqTheme.ink)
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .ufuqGlass(radius: 16)
        .overlay {
            if focus?.wrappedValue ?? localFocus {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(UfuqTheme.action, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// Shared spacing for a screen's search field, optional accessory and filters.
struct UfuqSearchFilters<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
