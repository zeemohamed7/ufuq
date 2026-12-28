import SwiftUI

struct UfuqAccountDirectoryRow: View {
    var userID: String? = nil
    let name: String
    let email: String
    let status: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: 12) {
            UserAvatar(userID: userID, name: name)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.subheadline.weight(.bold)).lineLimit(1)
                Text(email).font(.caption).foregroundStyle(UfuqTheme.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(status)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isActive ? UfuqTheme.success : UfuqTheme.gold)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(UfuqTheme.border)
                .frame(height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
