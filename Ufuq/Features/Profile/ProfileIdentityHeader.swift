import SwiftUI
import UfuqModels

struct ProfileIdentityHeader: View {
    let account: UserAccount
    let details: [String]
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

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(account.displayName).font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let onEditName {
                        Button(action: onEditName) {
                            Image(systemName: "pencil")
                                .frame(width: 44, height: 44)
                        }
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityLabel("Edit name")
                    }
                }
                ForEach(details.filter { !$0.isEmpty }, id: \.self) { detail in
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(UfuqTheme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
