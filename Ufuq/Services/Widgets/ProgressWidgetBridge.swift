import Foundation
import Observation
import UfuqModels
import WidgetKit

@MainActor
enum ProgressWidgetBridge {
    static func syncStudentProject(_ project: Project, timeline: JourneyTimeline) {
        let snapshot = ProgressWidgetSnapshot.active(project: project, timeline: timeline)
        sync(snapshot)
    }

    static func syncNoActiveProject() {
        sync(.noActiveProject())
    }

    static func clearForNonStudentOrSignedOut() {
        sync(.signedOut())
    }

    private static func sync(_ snapshot: ProgressWidgetSnapshot) {
        let existing = ProgressWidgetStore.load()
        guard existing.status != snapshot.status ||
              existing.projectID != snapshot.projectID ||
              existing.projectTitle != snapshot.projectTitle ||
              existing.approvedCount != snapshot.approvedCount ||
              existing.totalCount != snapshot.totalCount ||
              existing.currentMilestoneID != snapshot.currentMilestoneID ||
              existing.currentStageShortName != snapshot.currentStageShortName ||
              existing.smallFooterText != snapshot.smallFooterText ||
              existing.mediumSubtitleText != snapshot.mediumSubtitleText ||
              existing.canAddUpdate != snapshot.canAddUpdate else {
            return
        }
        ProgressWidgetStore.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: UfuqWidgetConstants.kind)
    }
}

@MainActor
@Observable
final class WidgetNavigationRouter {
    private(set) var pendingRoute: WidgetRoute?

    func open(_ url: URL) {
        guard let route = WidgetRoute(url: url) else { return }
        pendingRoute = route
    }

    func consume() -> WidgetRoute? {
        let route = pendingRoute
        pendingRoute = nil
        return route
    }

    func clear() {
        pendingRoute = nil
    }
}
