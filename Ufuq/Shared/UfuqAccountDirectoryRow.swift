import SwiftUI

struct UfuqAccountDirectoryRow: View {
    var userID: String? = nil
    let name: String
    let email: String
    let status: String
    let isActive: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    HStack(spacing: 12) {
                        UserAvatar(userID: userID, name: name)
                        identity
                    }
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        Spacer(minLength: 0)
                        statusLabel
                        chevron
                    }
                }
            } else {
                HStack(spacing: 12) {
                    UserAvatar(userID: userID, name: name)
                    identity
                    Spacer(minLength: 4)
                    statusLabel
                    chevron
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.horizontal, UfuqTheme.spacing)
        .padding(.vertical, UfuqTheme.contentSpacing)
        .ufuqGlass(radius: 20)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.subheadline.weight(.bold))
            Text(email).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var statusLabel: some View {
        Text(status)
            .font(.caption.weight(.semibold))
            .foregroundStyle(isActive ? UfuqTheme.success : UfuqTheme.gold)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(UfuqTheme.secondaryText)
            .accessibilityHidden(true)
    }
}
