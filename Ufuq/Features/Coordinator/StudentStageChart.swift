import SwiftUI
import UfuqModels

struct StudentStageChart: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var visible = false
    let stages: [StudentStageBucket]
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
        let values = stages.map(\.count)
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
                    LabeledContent(stageLabel(index), value: String(values[index]))
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    bars(values, peak: peak)
                    ScrollView(.horizontal) {
                        bars(values, peak: peak)
                    }
                }
            }
        }
        .foregroundStyle(UfuqTheme.ink)
        .onScrollVisibilityChange(threshold: 0.15) { if $0 { visible = true } }
    }

    private func stageLabel(_ index: Int) -> String {
        guard let stage = stages[index].stage, JourneyStage.defaults.contains(stage) else {
            return "Stage \(index + 1)"
        }
        return "\(index + 1) \(stage.workspaceName)"
    }

    private func bars(_ values: [Int], peak: Int) -> some View {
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
                        .scaleEffect(y: visible || reduced ? 1 : 0, anchor: .bottom)
                        .animation(reduced ? nil : .easeOut(duration: 0.5).delay(Double(min(index, 8)) * 0.04), value: visible)
                    Text(String(index + 1))
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
                .frame(minWidth: 32, maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(stageLabel(index))
                .accessibilityValue(studentCount(count))
            }
        }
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
