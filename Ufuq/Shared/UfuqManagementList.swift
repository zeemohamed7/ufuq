import SwiftUI

struct UfuqManagementList<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.secondaryText)
                .padding(.horizontal, UfuqTheme.contentSpacing)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: content)
                .buttonStyle(.plain)
                .padding(.horizontal, UfuqTheme.contentSpacing)
                .padding(.vertical, 4)
                .ufuqGlass()
        }
    }
}

struct UfuqManagementDivider: View {
    var body: some View {
        Divider().padding(.leading, 32 + UfuqTheme.contentSpacing)
    }
}

struct UfuqManagementRow: View {
    let title: String
    let symbol: String
    let color: Color
    var count: Int? = nil
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.ink)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            Spacer(minLength: UfuqTheme.compactSpacing)
            if let count, count > 0 {
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(UfuqTheme.onAction)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(UfuqTheme.action, in: Capsule())
                    .accessibilityLabel("\(count) pending")
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.vertical, subtitle == nil ? 0 : 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
