import SwiftUI

struct UfuqActionQueueHeader<Destination: View>: View {
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        HStack {
            Text("Action queue").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            NavigationLink(destination: destination) {
                HStack(spacing: 4) {
                    Text("View all")
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
        }
    }
}

struct UfuqEmptyActionQueue: View {
    var title = "No pending actions"
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: "checkmark.circle")
                .font(.title2)
                .foregroundStyle(UfuqTheme.action)
                .padding(8)
                .background(UfuqTheme.action.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.ink)
                Text(message).font(.footnote)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ufuqGlass(radius: 16)
        .accessibilityElement(children: .combine)
    }
}
