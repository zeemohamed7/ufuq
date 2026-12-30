import Foundation
import UfuqModels

/// Notification categories shown in NotificationSettingsView and used to filter AlertsView on this device.
enum NotificationPreferenceCategory: CaseIterable, Identifiable, Sendable {
    case clpDeadlines
    case supervisorFeedback
    case applications
    case recommendations
    case partnerRegistrations
    case meetings

    var id: String { storageKey }

    var storageKey: String {
        switch self {
        case .clpDeadlines: "notif.deadlines"
        case .supervisorFeedback: "notif.feedback"
        case .applications: "notif.applications"
        case .recommendations: "notif.recommendations"
        case .partnerRegistrations: "notif.partnerRegistrations"
        case .meetings: "notif.meetings"
        }
    }

    func title(for role: UserRole?) -> String {
        switch (self, role) {
        case (.clpDeadlines, .supervisor), (.clpDeadlines, .coordinator):
            "Milestone deadlines"
        case (.clpDeadlines, _):
            "CLP deadlines"
        case (.supervisorFeedback, .supervisor):
            "Student submissions & projects"
        case (.supervisorFeedback, .industryPartner):
            "Project updates"
        case (.supervisorFeedback, .coordinator):
            "Projects & supervision"
        case (.supervisorFeedback, _):
            "Supervisor feedback"
        case (.applications, .industryPartner):
            "Applications & offers"
        case (.applications, _):
            "Applications"
        case (.recommendations, _):
            "Recommendations"
        case (.partnerRegistrations, _):
            "Partner registrations"
        case (.meetings, _):
            "Meetings"
        }
    }

    func subtitle(for role: UserRole?) -> String {
        switch (self, role) {
        case (.clpDeadlines, .supervisor), (.clpDeadlines, .coordinator):
            "Stage due dates and checkpoint updates"
        case (.clpDeadlines, _):
            "Stage due dates and upcoming milestones"
        case (.supervisorFeedback, .supervisor):
            "New milestone submissions and project assignments"
        case (.supervisorFeedback, .industryPartner):
            "Assigned placement projects and workspace updates"
        case (.supervisorFeedback, .coordinator):
            "Supervisor assignments and cohort project activity"
        case (.supervisorFeedback, _):
            "Reviews, supervisor assignment, and project updates"
        case (.applications, .industryPartner):
            "Student responses to offers and applicant activity"
        case (.applications, _):
            "Application updates and offer responses"
        case (.recommendations, _):
            "Suggested opportunities matching your profile"
        case (.partnerRegistrations, _):
            "New industry partner requests awaiting review"
        case (.meetings, _):
            "Invitations, responses, cancellations and Teams links"
        }
    }

    var systemImage: String {
        switch self {
        case .clpDeadlines: "list.clipboard"
        case .supervisorFeedback: "person"
        case .applications: "doc.text"
        case .recommendations: "sparkles"
        case .partnerRegistrations: "building.2.crop.circle"
        case .meetings: "calendar"
        }
    }

    static func categories(for role: UserRole?) -> [Self] {
        switch role {
        case .industryPartner:
            [.applications, .supervisorFeedback, .meetings]
        case .supervisor:
            [.supervisorFeedback, .clpDeadlines, .meetings]
        case .coordinator:
            [.partnerRegistrations, .supervisorFeedback, .clpDeadlines]
        case .student, nil:
            [.clpDeadlines, .supervisorFeedback, .applications, .recommendations, .meetings]
        }
    }

    static func category(for notification: AppNotification) -> Self {
        switch notification.destination {
        case .milestone, .clpStructure: .clpDeadlines
        case .submission, .project, .blockerMessage: .supervisorFeedback
        case .application: .applications
        case .opportunity: .recommendations
        case .meeting: .meetings
        }
    }
}

struct NotificationPreferenceFilter: Equatable, Sendable {
    var clpDeadlines: Bool
    var supervisorFeedback: Bool
    var applications: Bool
    var recommendations: Bool
    var partnerRegistrations = true
    var meetings = true

    func isEnabled(_ category: NotificationPreferenceCategory) -> Bool {
        switch category {
        case .clpDeadlines: clpDeadlines
        case .supervisorFeedback: supervisorFeedback
        case .applications: applications
        case .recommendations: recommendations
        case .partnerRegistrations: partnerRegistrations
        case .meetings: meetings
        }
    }

    func allEnabled(for role: UserRole?) -> Bool {
        NotificationPreferenceCategory.categories(for: role).allSatisfy { isEnabled($0) }
    }

    func noneEnabled(for role: UserRole?) -> Bool {
        NotificationPreferenceCategory.categories(for: role).allSatisfy { !isEnabled($0) }
    }

    func allows(_ notification: AppNotification) -> Bool {
        isEnabled(NotificationPreferenceCategory.category(for: notification))
    }

    var allowsPartnerRegistrations: Bool {
        partnerRegistrations
    }

    var localPlannerPreferences: LocalNotificationPreferences {
        LocalNotificationPreferences(
            clpDeadlines: clpDeadlines,
            meetings: meetings,
            partnerRegistrations: partnerRegistrations
        )
    }

    static func current(from defaults: UserDefaults = .standard) -> Self {
        func boolValue(_ key: String) -> Bool {
            defaults.object(forKey: key) as? Bool ?? true
        }
        return NotificationPreferenceFilter(
            clpDeadlines: boolValue(NotificationPreferenceCategory.clpDeadlines.storageKey),
            supervisorFeedback: boolValue(NotificationPreferenceCategory.supervisorFeedback.storageKey),
            applications: boolValue(NotificationPreferenceCategory.applications.storageKey),
            recommendations: boolValue(NotificationPreferenceCategory.recommendations.storageKey),
            partnerRegistrations: boolValue(NotificationPreferenceCategory.partnerRegistrations.storageKey),
            meetings: boolValue(NotificationPreferenceCategory.meetings.storageKey)
        )
    }
}

enum PartnerRegistrationAlertState {
    static let storageKey = "notif.seenPartnerRegistrations"

    static func token(id: String, updatedAt: Date) -> String {
        "\(id):\(Int64((updatedAt.timeIntervalSince1970 * 1000).rounded()))"
    }

    static func token(for registration: IndustryPartnerRegistration) -> String {
        token(id: registration.id, updatedAt: registration.updatedAt)
    }

    static func isSeen(id: String, updatedAt: Date, stored: String) -> Bool {
        tokens(from: stored).contains(token(id: id, updatedAt: updatedAt))
    }

    static func isSeen(_ registration: IndustryPartnerRegistration, stored: String) -> Bool {
        isSeen(id: registration.id, updatedAt: registration.updatedAt, stored: stored)
    }

    static func markSeen(_ registrations: [IndustryPartnerRegistration], stored: inout String) {
        var set = tokens(from: stored)
        for registration in registrations {
            set.insert(token(for: registration))
        }
        stored = set.sorted().joined(separator: "\n")
    }

    private static func tokens(from stored: String) -> Set<String> {
        Set(stored.split(separator: "\n").map(String.init))
    }
}
