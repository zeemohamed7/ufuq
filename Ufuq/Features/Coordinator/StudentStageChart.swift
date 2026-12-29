import SwiftUI
import UfuqModels

struct StudentStageChart: View {
    let counts: [JourneyStage: Int]
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 94

    private let colors: [Color] = [
        Color(red: 0.72, green: 0.62, blue: 1),
        Color(red: 0.57, green: 0.66, blue: 1),
        Color(red: 0.49, green: 0.71, blue: 1),
        Color(red: 0.50, green: 0.85, blue: 0.90),
        Color(red: 0.46, green: 0.87, blue: 0.65),
        Color(red: 0.98, green: 0.78, blue: 0.42),
        Color(red: 1, green: 0.60, blue: 0.71)
    ]

    var body: some View {
        let stages = JourneyStage.defaults
        let values = stages.map { counts[$0, default: 0] }
        let total = values.reduce(0, +)
        let peak = max(values.max() ?? 0, 1)
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title.fixedSize()
                    Spacer()
                    studentCount(total).fixedSize()
                }
                VStack(alignment: .leading) {
                    title
                    studentCount(total)
                }
            }
            if total == 0 {
                Text("No student stages to show yet.")
                    .foregroundStyle(UfuqTheme.secondaryText)
            } else if typeSize.isAccessibilitySize {
                ForEach(stages.indices, id: \.self) { index in
                    LabeledContent(stages[index].workspaceName, value: String(values[index]))
                }
            } else {
                HStack(alignment: .bottom, spacing: 7) {
                    ForEach(stages.indices, id: \.self) { index in
                        let count = values[index]
                        let color = colors[index % colors.count]
                        VStack(spacing: 6) {
                            Text(String(count))
                                .font(.subheadline.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 3,
                                                   bottomTrailingRadius: 3, topTrailingRadius: 9)
                                .fill(LinearGradient(colors: [color, color.opacity(0.36)],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(height: barHeight * CGFloat(count) / CGFloat(peak))
                            Text(String(index + 1))
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Stage \(index + 1), \(stages[index].workspaceName)")
                        .accessibilityValue(studentCount(count))
                    }
                }
                HStack {
                    Text("1 Launch")
                    Spacer()
                    Text("7 Landing")
                }
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
            }
        }
        .foregroundStyle(UfuqTheme.ink)
    }

    private var title: some View {
        Text("Where students are").font(.title3.bold()).accessibilityAddTraits(.isHeader)
    }

    private func studentCount(_ count: Int) -> Text {
        Text(count == 1 ? "1 student" : "\(count) students")
            .font(.subheadline)
            .foregroundColor(UfuqTheme.secondaryText)
    }
}
