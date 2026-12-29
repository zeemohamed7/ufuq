import Foundation

public struct LocalNotificationPreferences: Equatable, Sendable {
    public var clpDeadlines: Bool
    public var meetings: Bool
    public var partnerRegistrations: Bool

    public init(
        clpDeadlines: Bool = true,
        meetings: Bool = true,
        partnerRegistrations: Bool = true
    ) {
        self.clpDeadlines = clpDeadlines
        self.meetings = meetings
        self.partnerRegistrations = partnerRegistrations
    }
}

public struct LocalNotificationPayload: Equatable, Sendable {
    public static let livePrefix = "ufuq.live."
    public static let reminderPrefix = "ufuq.reminder."
    public static let routeKey = "route"
    public static let destinationKey = "destination"
    public static let recordIDKey = "recordID"
    public static let alertsRoute = "alerts"

    public let id: String
    public let title: String
    public let body: String
    public let fireDate: Date?
    public let destination: String?
    public let recordID: String?
    public let route: String

    public init(
        id: String,
        title: String,
        body: String,
        fireDate: Date? = nil,
        destination: String? = nil,
        recordID: String? = nil,
        route: String = LocalNotificationPayload.alertsRoute
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.fireDate = fireDate
        self.destination = destination
        self.recordID = recordID
        self.route = route
    }

    public var userInfo: [String: String] {
        var info = [Self.routeKey: route]
        if let destination, !destination.isEmpty {
            info[Self.destinationKey] = destination
        }
        if let recordID, !recordID.isEmpty {
            info[Self.recordIDKey] = recordID
        }
        return info
    }
}

public enum LocalNotificationPlanner: Sendable {
    public static let maxPendingReminders = 60

    private static let dayOffsetSeconds: TimeInterval = 86_400
    private static let hourOffsetSeconds: TimeInterval = 3_600
    private static let quarterHourOffsetSeconds: TimeInterval = 900
    private static let minimumLeadSeconds: TimeInterval = 20
    private static let shortDeadlineLeadSeconds: TimeInterval = 300
    private static let shortMeetingLeadSeconds: TimeInterval = 60
    private static let immediateFloorSeconds: TimeInterval = 10

    public static func plannedReminders(
        uid: String,
        role: UserRole,
        projects: [Project],
        timelinesByProjectID: [String: JourneyTimeline],
        meetingRequests: [MeetingRequest],
        teamMeetings: [ProjectMeeting],
        preferences: LocalNotificationPreferences,
        now: Date = Date(),
        limit: Int = maxPendingReminders
    ) -> [LocalNotificationPayload] {
        let combined =
            deadlineReminders(
                uid: uid,
                role: role,
                projects: projects,
                timelinesByProjectID: timelinesByProjectID,
                enabled: preferences.clpDeadlines,
                now: now
            ) +
            meetingReminders(
                uid: uid,
                role: role,
                projects: projects,
                meetingRequests: meetingRequests,
                teamMeetings: teamMeetings,
                enabled: preferences.meetings,
                now: now
            )

        var uniqueByID: [String: LocalNotificationPayload] = [:]
        for item in combined {
            if let existing = uniqueByID[item.id] {
                let existingDate = existing.fireDate ?? .distantFuture
                let candidateDate = item.fireDate ?? .distantFuture
                if candidateDate < existingDate {
                    uniqueByID[item.id] = item
                }
            } else {
                uniqueByID[item.id] = item
            }
        }

        let sorted = uniqueByID.values.sorted { left, right in
            let leftDate = left.fireDate ?? .distantFuture
            let rightDate = right.fireDate ?? .distantFuture
            if leftDate != rightDate { return leftDate < rightDate }
            return left.id < right.id
        }

        return Array(sorted.prefix(max(0, limit)))
    }

    public static func deadlineReminders(
        uid: String,
        role: UserRole,
        projects: [Project],
        timelinesByProjectID: [String: JourneyTimeline],
        enabled: Bool,
        now: Date = Date()
    ) -> [LocalNotificationPayload] {
        guard enabled, role == .student else { return [] }

        var reminders: [LocalNotificationPayload] = []
        for project in projects where project.status == .active && project.studentIDs.contains(uid) {
            guard let timeline = timelinesByProjectID[project.id] else { continue }
            let projectTitle = nonEmpty(project.title) ?? "Active Project"

            for node in timeline.nodes {
                guard let milestone = node.milestone,
                      milestone.studentID == uid,
                      [.upcoming, .inProgress, .changesRequested].contains(milestone.status),
                      let dueDate = node.dueDate else { continue }

                let stageTitle = nonEmpty(node.title) ?? node.stage.widgetShortName
                let dayFireDate = dueDate.addingTimeInterval(-dayOffsetSeconds)
                let hourFireDate = dueDate.addingTimeInterval(-hourOffsetSeconds)

                if dayFireDate > now {
                    reminders.append(LocalNotificationPayload(
                        id: "\(LocalNotificationPayload.reminderPrefix)milestone.\(project.id).\(milestone.id).24h",
                        title: "Due tomorrow: \(stageTitle)",
                        body: "\(projectTitle) milestone is due in 24 hours.",
                        fireDate: dayFireDate,
                        destination: NotificationDestination.milestone.rawValue,
                        recordID: milestone.id
                    ))
                }

                if hourFireDate > now {
                    reminders.append(LocalNotificationPayload(
                        id: "\(LocalNotificationPayload.reminderPrefix)milestone.\(project.id).\(milestone.id).1h",
                        title: "Due in 1 hour: \(stageTitle)",
                        body: "\(projectTitle) milestone is due in 1 hour.",
                        fireDate: hourFireDate,
                        destination: NotificationDestination.milestone.rawValue,
                        recordID: milestone.id
                    ))
                } else if dueDate > now.addingTimeInterval(minimumLeadSeconds) {
                    let fireDate = max(
                        now.addingTimeInterval(immediateFloorSeconds),
                        dueDate.addingTimeInterval(-shortDeadlineLeadSeconds)
                    )
                    reminders.append(LocalNotificationPayload(
                        id: "\(LocalNotificationPayload.reminderPrefix)milestone.\(project.id).\(milestone.id).soon",
                        title: "Due soon: \(stageTitle)",
                        body: "\(projectTitle) milestone deadline is approaching.",
                        fireDate: fireDate,
                        destination: NotificationDestination.milestone.rawValue,
                        recordID: milestone.id
                    ))
                }
            }
        }
        return reminders
    }

    public static func meetingReminders(
        uid: String,
        role: UserRole,
        projects: [Project],
        meetingRequests: [MeetingRequest],
        teamMeetings: [ProjectMeeting],
        enabled: Bool,
        now: Date = Date()
    ) -> [LocalNotificationPayload] {
        guard enabled else { return [] }

        var activeProjectsByID: [String: Project] = [:]
        for project in projects where project.status == .active && activeProjectsByID[project.id] == nil {
            activeProjectsByID[project.id] = project
        }

        var reminders: [LocalNotificationPayload] = []

        for request in meetingRequests {
            guard let project = activeProjectsByID[request.projectID] else { continue }
            let active = project.studentIDs.contains(request.studentID)
                && project.supervisorIDs.contains(request.supervisorID)
            guard request.listState(uid: uid, role: role, active: active, at: now) == .confirmed,
                  let payload = meetingReminderPayload(
                      kind: "meetingReq",
                      recordID: request.id,
                      project: project,
                      agenda: request.agenda,
                      startsAt: request.startsAt,
                      isTeam: false,
                      now: now
                  ) else { continue }
            reminders.append(payload)
        }

        for meeting in teamMeetings {
            guard let project = activeProjectsByID[meeting.projectID],
                  meeting.listState(uid: uid, active: true, at: now) == .confirmed,
                  let payload = meetingReminderPayload(
                      kind: "teamMeeting",
                      recordID: meeting.id,
                      project: project,
                      agenda: meeting.agenda,
                      startsAt: meeting.startsAt,
                      isTeam: true,
                      now: now
                  ) else { continue }
            reminders.append(payload)
        }

        return reminders
    }

    private static func meetingReminderPayload(
        kind: String,
        recordID: String,
        project: Project,
        agenda: String,
        startsAt: Date,
        isTeam: Bool,
        now: Date
    ) -> LocalNotificationPayload? {
        let projectTitle = nonEmpty(project.title) ?? "Active Project"
        let agendaText = nonEmpty(agenda) ?? "Scheduled meeting"
        let quarterFireDate = startsAt.addingTimeInterval(-quarterHourOffsetSeconds)

        if quarterFireDate > now {
            return LocalNotificationPayload(
                id: "\(LocalNotificationPayload.reminderPrefix)\(kind).\(recordID).15m",
                title: isTeam ? "Team meeting in 15 minutes" : "Meeting in 15 minutes",
                body: "\(projectTitle): \(agendaText)",
                fireDate: quarterFireDate,
                destination: NotificationDestination.meeting.rawValue,
                recordID: recordID
            )
        }

        if startsAt > now.addingTimeInterval(minimumLeadSeconds) {
            let fireDate = max(
                now.addingTimeInterval(immediateFloorSeconds),
                startsAt.addingTimeInterval(-shortMeetingLeadSeconds)
            )
            return LocalNotificationPayload(
                id: "\(LocalNotificationPayload.reminderPrefix)\(kind).\(recordID).soon",
                title: isTeam ? "Team meeting starting soon" : "Meeting starting soon",
                body: "\(projectTitle): \(agendaText)",
                fireDate: fireDate,
                destination: NotificationDestination.meeting.rawValue,
                recordID: recordID
            )
        }

        return nil
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

public struct ForegroundBannerTracker: Sendable {
    public static let maxPerBatch = 5

    public private(set) var notificationsSeeded = false
    public private(set) var seenNotificationIDs: Set<String> = []
    public private(set) var registrationsSeeded = false
    public private(set) var seenRegistrationTokens: Set<String> = []

    public init() {}

    public mutating func reset() {
        notificationsSeeded = false
        seenNotificationIDs = []
        registrationsSeeded = false
        seenRegistrationTokens = []
    }

    public mutating func consume(
        notifications: [AppNotification],
        isAllowed: (AppNotification) -> Bool
    ) -> [LocalNotificationPayload] {
        let unread = notifications.filter { $0.readAt == nil }
        if !notificationsSeeded {
            notificationsSeeded = true
            seenNotificationIDs.formUnion(unread.map(\.id))
            return []
        }

        var fresh: [AppNotification] = []
        for item in unread where seenNotificationIDs.insert(item.id).inserted {
            if isAllowed(item) {
                fresh.append(item)
            }
        }

        guard !fresh.isEmpty else { return [] }
        let chronological = fresh.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id < $1.id
        }
        return chronological.suffix(Self.maxPerBatch).map { item in
            LocalNotificationPayload(
                id: "\(LocalNotificationPayload.livePrefix)notif.\(item.id)",
                title: item.title,
                body: item.message,
                fireDate: nil,
                destination: item.destination.rawValue,
                recordID: item.recordID
            )
        }
    }

    public mutating func consumePartnerRegistrations(
        _ registrations: [IndustryPartnerRegistration],
        enabled: Bool
    ) -> [LocalNotificationPayload] {
        if !registrationsSeeded {
            registrationsSeeded = true
            seenRegistrationTokens.formUnion(registrations.map(Self.registrationToken))
            return []
        }

        var fresh: [IndustryPartnerRegistration] = []
        for registration in registrations where seenRegistrationTokens.insert(Self.registrationToken(registration)).inserted {
            if enabled {
                fresh.append(registration)
            }
        }

        guard !fresh.isEmpty else { return [] }
        let chronological = fresh.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
            return $0.id < $1.id
        }
        return chronological.suffix(Self.maxPerBatch).map { registration in
            let statusDetail = registration.emailVerifiedAt == nil
                ? "Awaiting email verification"
                : "Email verified — ready for review"
            return LocalNotificationPayload(
                id: "\(LocalNotificationPayload.livePrefix)partnerReg.\(registration.id)",
                title: "\(registration.organizationName) registered",
                body: "\(registration.contactName) · \(statusDetail)",
                fireDate: nil,
                destination: "partnerRegistration",
                recordID: registration.id
            )
        }
    }

    public static func registrationToken(_ registration: IndustryPartnerRegistration) -> String {
        "\(registration.id):\(Int64((registration.updatedAt.timeIntervalSince1970 * 1000).rounded()))"
    }

    public static func badgeCount(
        unreadNotifications: [AppNotification]?,
        unseenPendingRegistrations: Int,
        chatAlertCount: Int,
        role: UserRole?,
        partnerRegistrationsEnabled: Bool,
        isAllowed: (AppNotification) -> Bool
    ) -> Int {
        let personalCount = unreadNotifications?.filter(isAllowed).count ?? 0
        let registrationCount = (role == .coordinator && partnerRegistrationsEnabled)
            ? max(0, unseenPendingRegistrations)
            : 0
        return max(0, personalCount + registrationCount + max(0, chatAlertCount))
    }
}
