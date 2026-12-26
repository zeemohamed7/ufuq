import SwiftUI
import UfuqModels

struct ProfileIdentityHeader: View {
    let account: UserAccount
    let details: [String]
    var onEditProfile: (() -> Void)?
    var onEditName: (() -> Void)?

    private var initials: String {
        account.displayName.split(whereSeparator: \.isWhitespace)
            .prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            ZStack {
                Circle().fill(UfuqTheme.action.opacity(0.12))
                Text(initials).font(.title2.bold())
                if let url = account.avatar?.secureURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }
            }
            .frame(width: 80, height: 80)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(UfuqTheme.action.opacity(0.3)))
            .accessibilityHidden(true)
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
                HStack(spacing: 4) {
                    if let onEditName {
                        Button(action: onEditName) {
                            Text(account.displayName).font(.title2.bold())
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(account.displayName), edit name")
                    } else {
                        Text(account.displayName).font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                    }

                }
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
