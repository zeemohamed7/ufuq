import Foundation

public enum UfuqWidgetConstants {
    public static let appGroupID = "group.bh.edu.polytechnic.ufuq"
    public static let kind = "UfuqProgressWidget"
    public static let storageKey = "progressWidget.snapshot.v1"
    public static let urlScheme = "ufuq"
}

public enum WidgetRouteAction: String, Codable, Sendable {
    case viewProgress = "progress"
    case addUpdate = "add-update"
}

public struct WidgetRoute: Equatable, Sendable {
    public let action: WidgetRouteAction
    public let projectID: String?
    public let milestoneID: String?

    public init(action: WidgetRouteAction, projectID: String? = nil, milestoneID: String? = nil) {
        self.action = action
        self.projectID = Self.sanitized(projectID)
        self.milestoneID = Self.sanitized(milestoneID)
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == UfuqWidgetConstants.urlScheme,
              let host = url.host?.lowercased(),
              let action = WidgetRouteAction(rawValue: host) else {
            return nil
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let projectID = items.first(where: { $0.name == "projectID" })?.value
        let milestoneID = items.first(where: { $0.name == "milestoneID" })?.value
        self.init(action: action, projectID: projectID, milestoneID: milestoneID)
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = UfuqWidgetConstants.urlScheme
        components.host = action.rawValue
        var queryItems: [URLQueryItem] = []
        if let projectID {
            queryItems.append(URLQueryItem(name: "projectID", value: projectID))
        }
        if let milestoneID {
            queryItems.append(URLQueryItem(name: "milestoneID", value: milestoneID))
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        return components.url!
    }

    private static func sanitized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !trimmed.contains("/") else {
            return nil
        }
        return trimmed
    }
}

public enum ProgressWidgetStatus: String, Codable, Sendable {
    case signedOut
    case noActiveProject
    case active
}

public struct ProgressWidgetSnapshot: Codable, Equatable, Sendable {
    public var status: ProgressWidgetStatus
    public var projectID: String?
    public var projectTitle: String
    public var approvedCount: Int
    public var totalCount: Int
    public var currentMilestoneID: String?
    public var currentStageShortName: String?
    public var smallFooterText: String
    public var mediumSubtitleText: String
    public var canAddUpdate: Bool
    public var updatedAt: Date

    public init(
        status: ProgressWidgetStatus,
        projectID: String?,
        projectTitle: String,
        approvedCount: Int,
        totalCount: Int,
        currentMilestoneID: String?,
        currentStageShortName: String?,
        smallFooterText: String,
        mediumSubtitleText: String,
        canAddUpdate: Bool,
        updatedAt: Date = .now
    ) {
        self.status = status
        self.projectID = projectID
        self.projectTitle = projectTitle
        self.approvedCount = max(0, approvedCount)
        self.totalCount = max(0, totalCount)
        self.currentMilestoneID = currentMilestoneID
        self.currentStageShortName = currentStageShortName
        self.smallFooterText = smallFooterText
        self.mediumSubtitleText = mediumSubtitleText
        self.canAddUpdate = canAddUpdate
        self.updatedAt = updatedAt
    }

    public var progressFraction: Double {
        guard totalCount > 0 else { return 0 }
        return min(1, max(0, Double(approvedCount) / Double(totalCount)))
    }

    public var fractionText: String {
        guard status == .active, totalCount > 0 else { return "0 / 0" }
        return "\(approvedCount) / \(totalCount)"
    }

    public var viewProgressURL: URL {
        WidgetRoute(action: .viewProgress, projectID: projectID).url
    }

    public var addUpdateURL: URL {
        WidgetRoute(
            action: canAddUpdate ? .addUpdate : .viewProgress,
            projectID: projectID,
            milestoneID: canAddUpdate ? currentMilestoneID : nil
        ).url
    }

    public static let preview = Self(
        status: .active,
        projectID: "preview-project",
        projectTitle: "Campus Companion",
        approvedCount: 3,
        totalCount: 7,
        currentMilestoneID: "checkpoint",
        currentStageShortName: "Checkpoint",
        smallFooterText: "Next: Checkpoint",
        mediumSubtitleText: "Checkpoint · Next progress update",
        canAddUpdate: true
    )

    public static func signedOut(updatedAt: Date = .now) -> Self {
        Self(
            status: .signedOut,
            projectID: nil,
            projectTitle: "Ufuq Progress",
            approvedCount: 0,
            totalCount: 0,
            currentMilestoneID: nil,
            currentStageShortName: nil,
            smallFooterText: "Open Ufuq",
            mediumSubtitleText: "Sign in as a student to track progress.",
            canAddUpdate: false,
            updatedAt: updatedAt
        )
    }

    public static func noActiveProject(updatedAt: Date = .now) -> Self {
        Self(
            status: .noActiveProject,
            projectID: nil,
            projectTitle: "No Active Project",
            approvedCount: 0,
            totalCount: 0,
            currentMilestoneID: nil,
            currentStageShortName: nil,
            smallFooterText: "View projects",
            mediumSubtitleText: "Progress appears once assigned.",
            canAddUpdate: false,
            updatedAt: updatedAt
        )
    }

    public static func active(
        project: Project,
        timeline: JourneyTimeline,
        now: Date = .now
    ) -> Self {
        let trimmedTitle = project.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectTitle = trimmedTitle.isEmpty ? "Active Project" : trimmedTitle
        let approved = timeline.approvedCount
        let total = timeline.applicableCount

        guard let current = timeline.current else {
            let smallFooter: String
            let mediumSubtitle: String
            if timeline.nodes.isEmpty || timeline.hasUnassignedStages {
                smallFooter = "Awaiting milestones"
                mediumSubtitle = "Awaiting milestone assignment"
            } else if timeline.progress == nil {
                smallFooter = "No active stages"
                mediumSubtitle = "No applicable stages"
            } else {
                smallFooter = "All stages approved"
                mediumSubtitle = "All applicable milestones approved"
            }

            return Self(
                status: .active,
                projectID: project.id,
                projectTitle: projectTitle,
                approvedCount: approved,
                totalCount: total,
                currentMilestoneID: nil,
                currentStageShortName: nil,
                smallFooterText: smallFooter,
                mediumSubtitleText: mediumSubtitle,
                canAddUpdate: false,
                updatedAt: now
            )
        }

        let stageName = current.stage.widgetDisplayName(customTitle: timeline.title(for: current.stage))
        let canAddUpdate = isMilestoneOpenForUpdate(current, in: timeline)
        let smallFooter: String
        let mediumSubtitle: String

        switch current.status {
        case .pendingReview:
            smallFooter = "In review: \(stageName)"
            mediumSubtitle = "\(stageName) · Awaiting supervisor review"
        case .changesRequested:
            smallFooter = "Revise: \(stageName)"
            mediumSubtitle = "\(stageName) · Changes requested"
        case .inProgress, .upcoming:
            if canAddUpdate {
                smallFooter = "Next: \(stageName)"
                mediumSubtitle = "\(stageName) · Next progress update"
            } else if JourneyStage.defaults.contains(current.stage) {
                smallFooter = "Next: \(stageName)"
                mediumSubtitle = "\(stageName) · Waiting on prior review"
            } else {
                smallFooter = "Next: \(stageName)"
                mediumSubtitle = "\(stageName) · Open stage details"
            }
        case .approved, .notApplicable:
            smallFooter = "Next: \(stageName)"
            mediumSubtitle = "\(stageName) · Progress overview"
        }

        return Self(
            status: .active,
            projectID: project.id,
            projectTitle: projectTitle,
            approvedCount: approved,
            totalCount: total,
            currentMilestoneID: current.id,
            currentStageShortName: stageName,
            smallFooterText: smallFooter,
            mediumSubtitleText: mediumSubtitle,
            canAddUpdate: canAddUpdate,
            updatedAt: now
        )
    }

    private static func isMilestoneOpenForUpdate(_ milestone: Milestone, in timeline: JourneyTimeline) -> Bool {
        guard JourneyStage.defaults.contains(milestone.stage) else { return false }
        let openStatus = milestone.status == .inProgress ||
            milestone.status == .changesRequested ||
            (milestone.stage != .launch && milestone.status == .upcoming)
        guard openStatus else { return false }

        guard let prerequisite = milestone.stage.widgetSubmissionPrerequisite else { return true }
        let isBiweekly = [.orbit, .firstContact, .checkpoint, .alignment].contains(milestone.stage)
        return timeline.milestones.contains { candidate in
            candidate.stage == prerequisite && (
                candidate.status == .approved ||
                candidate.status == .changesRequested ||
                (candidate.currentVersion ?? 0) > 1 ||
                (!isBiweekly && candidate.status == .notApplicable)
            )
        }
    }
}

public extension JourneyStage {
    var widgetShortName: String {
        switch self {
        case .launch: "Launch"
        case .orbit: "Orbit"
        case .firstContact: "First Contact"
        case .checkpoint: "Checkpoint"
        case .alignment: "Alignment"
        case .finalOrbit: "Final Orbit"
        case .landing: "Landing"
        default: "Custom stage"
        }
    }

    func widgetDisplayName(customTitle: String?) -> String {
        if !Self.defaults.contains(self),
           let customTitle = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !customTitle.isEmpty {
            return customTitle
        }
        return widgetShortName
    }

    var widgetSubmissionPrerequisite: JourneyStage? {
        switch self {
        case .orbit, .firstContact, .checkpoint, .alignment: .launch
        case .finalOrbit: .alignment
        case .landing: .finalOrbit
        default: nil
        }
    }
}

public enum ProgressWidgetStore {
    public static func sharedDefaults(suiteName: String = UfuqWidgetConstants.appGroupID) -> UserDefaults? {
        UserDefaults(suiteName: suiteName)
    }

    public static func load(from defaults: UserDefaults? = sharedDefaults()) -> ProgressWidgetSnapshot {
        guard let defaults,
              let data = defaults.data(forKey: UfuqWidgetConstants.storageKey),
              let snapshot = try? JSONDecoder().decode(ProgressWidgetSnapshot.self, from: data) else {
            return .signedOut()
        }
        return snapshot
    }

    public static func save(_ snapshot: ProgressWidgetSnapshot, to defaults: UserDefaults? = sharedDefaults()) {
        guard let defaults,
              let data = try? JSONEncoder().encode(snapshot) else {
            return
        }
        defaults.set(data, forKey: UfuqWidgetConstants.storageKey)
    }
}
