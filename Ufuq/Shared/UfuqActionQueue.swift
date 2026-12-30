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
    var crew: CrewRole? = nil

    var body: some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            if let crew {
                UfuqCrew(role: crew)
                    .overlay(alignment: .bottomTrailing) { DrawnCheck() }
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "checkmark.circle")
                    .font(.title2)
                    .foregroundStyle(UfuqTheme.action)
                    .padding(8)
                    .background(UfuqTheme.action.opacity(0.1), in: Circle())
                    .overlay {
                        Ellipse().stroke(UfuqTheme.action.opacity(0.45), lineWidth: 1)
                            .frame(width: 46, height: 24).rotationEffect(.degrees(-30))
                    }
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title == "No pending actions" ? "All systems clear" : title).font(.subheadline.weight(.semibold))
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

struct UfuqActionQueueCard: View {
    let symbol: String
    let tint: Color
    let status: String
    let title: String
    var subtitle: String? = nil
    var urgent = false

    var body: some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .background { if urgent { UrgentGlow(tint: tint) } }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(status).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                    Text(title).font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold())
                    .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ufuqGlass(radius: 18, interactive: true)
        .contentShape(Rectangle())
    }
}
