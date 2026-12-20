import Foundation
import UfuqModels

/// Notification categories shown in NotificationSettingsView and used to filter AlertsView on this device.
enum NotificationPreferenceCategory: CaseIterable, Identifiable, Sendable {
    case clpDeadlines
    case supervisorFeedback
    case applications
    case recommendations

    var id: String { storageKey }

    var storageKey: String {
        switch self {
        case .clpDeadlines: "notif.deadlines"
        case .supervisorFeedback: "notif.feedback"
        case .applications: "notif.applications"
        case .recommendations: "notif.recommendations"
        }
    }

    var title: String {
        switch self {
        case .clpDeadlines: "CLP deadlines"
        case .supervisorFeedback: "Supervisor feedback"
        case .applications: "Applications"
        case .recommendations: "Recommendations"
        }
    }

    var subtitle: String {
        switch self {
        case .clpDeadlines: "Stage due dates and upcoming milestones"
        case .supervisorFeedback: "Reviews and project workspace updates"
        case .applications: "Application updates and offer responses"
        case .recommendations: "Suggested opportunities matching your profile"
        }
    }

    var systemImage: String {
        switch self {
        case .clpDeadlines: "list.clipboard"
        case .supervisorFeedback: "person"
        case .applications: "doc.text"
        case .recommendations: "sparkles"
        }
    }

    static func category(for notification: AppNotification) -> Self {
        switch notification.destination {
        case .milestone: .clpDeadlines
        case .submission, .project: .supervisorFeedback
        case .application: .applications
        case .opportunity: .recommendations
        }
    }
}

struct NotificationPreferenceFilter: Equatable, Sendable {
    var clpDeadlines: Bool
    var supervisorFeedback: Bool
    var applications: Bool
    var recommendations: Bool

    var allEnabled: Bool {
        clpDeadlines && supervisorFeedback && applications && recommendations
    }

    var noneEnabled: Bool {
        !clpDeadlines && !supervisorFeedback && !applications && !recommendations
    }

    func allows(_ notification: AppNotification) -> Bool {
        switch NotificationPreferenceCategory.category(for: notification) {
        case .clpDeadlines: clpDeadlines
        case .supervisorFeedback: supervisorFeedback
        case .applications: applications
        case .recommendations: recommendations
        }
    }
}
