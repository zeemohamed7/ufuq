import SwiftUI
import UfuqModels
import WidgetKit

@main
struct UfuqProgressWidgetBundle: WidgetBundle {
    var body: some Widget {
        UfuqProgressWidget()
    }
}

struct UfuqProgressWidget: Widget {
    let kind = UfuqWidgetConstants.kind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ProgressWidgetProvider()) { entry in
            ProgressWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Project Progress")
        .description("Track approved CLP milestones and jump straight to your next update.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}
