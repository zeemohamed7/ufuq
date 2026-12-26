import Foundation
import UfuqModels
import WidgetKit

struct ProgressWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: ProgressWidgetSnapshot
}

struct ProgressWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProgressWidgetEntry {
        ProgressWidgetEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (ProgressWidgetEntry) -> Void) {
        let live = ProgressWidgetStore.load()
        let snapshot = (context.isPreview && live.status != .active) ? .preview : live
        completion(ProgressWidgetEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProgressWidgetEntry>) -> Void) {
        let snapshot = ProgressWidgetStore.load()
        let entry = ProgressWidgetEntry(date: .now, snapshot: snapshot)
        completion(Timeline(entries: [entry], policy: .never))
    }
}
