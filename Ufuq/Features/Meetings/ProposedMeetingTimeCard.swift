import SwiftUI

struct ProposedMeetingTimeCard: View {
    let date: Date
    let message: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Proposed new time", systemImage: "calendar.badge.clock")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .accessibilityAddTraits(.isHeader)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
            layout {
                VStack(spacing: 2) {
                    Text(date, format: .dateTime.month(.abbreviated))
                        .font(.caption.weight(.bold)).textCase(.uppercase)
                    Text(date, format: .dateTime.day())
                        .font(.title2.bold()).monospacedDigit()
                }
                .foregroundStyle(UfuqTheme.action)
                .frame(minWidth: 60, minHeight: 66)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.title2.bold())
                    Text(date, format: .dateTime.weekday(.wide).day().month(.abbreviated).year())
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Text(message).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .ufuqGlass(radius: UfuqTheme.radius)
        .accessibilityElement(children: .combine)
    }
}
