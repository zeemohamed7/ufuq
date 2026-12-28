import SwiftUI
import UfuqModels

struct ProfileIdentityHeader: View {
    let account: UserAccount
    let details: [String]
    var onEditProfile: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            UserAvatar(userID: account.id, name: account.displayName,
                       photoURL: account.avatar?.secureURL, size: 80)
            .overlay(Circle().strokeBorder(UfuqTheme.action.opacity(0.3)))
            .overlay(alignment: .bottomTrailing) {
                if let onEditProfile {
                    Button(action: onEditProfile) {
                        Image(systemName: "pencil")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 26, height: 26)
                            .background(UfuqTheme.surface, in: Circle())
                            .overlay(Circle().strokeBorder(UfuqTheme.action.opacity(0.35)))
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(UfuqTheme.action)
                    .accessibilityLabel("Edit profile")
                    .offset(x: 4, y: 4)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(account.displayName).font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                ForEach(details.filter { !$0.isEmpty }, id: \.self) { detail in
                    Text(detail).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(UfuqTheme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
