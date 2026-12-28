import Foundation

extension JourneyTemplate {
    public func isPublishedVersion(for project: Project) -> Bool {
        id == project.journeyTemplateID && cohortID == project.cohortID && publishedAt != nil &&
        !stages.isEmpty && Set(stages.map(\.stage)).count == stages.count
    }
}

/// One node per versioned stage. Missing assignments are visible but never actionable.
public struct JourneyTimeline: Sendable {
    public struct Node: Identifiable, Sendable {
        public let stage: JourneyStage
        public let id: String
        public let index: Int
        public let title: String?
        public let dueDate: Date?
        public let milestone: Milestone?
        public let submissionRequirements: [StageSubmissionRequirement]?

        public var planetAsset: String {
            let palette = JourneyStage.defaults
            let planet = palette.contains(stage) ? stage : palette[index % palette.count]
            return "Journey" + planet.rawValue.prefix(1).uppercased() + planet.rawValue.dropFirst()
        }
    }

    public let templateUnavailable: Bool
    public let hasPublishedTemplate: Bool
    public let nodes: [Node]
    public let milestones: [Milestone]
    public let current: Milestone?
    public let applicableCount: Int
    public let approvedCount: Int
    public var progress: Double? {
        applicableCount == 0 ? nil : Double(approvedCount) / Double(applicableCount)
    }
    public var hasUnassignedStages: Bool { nodes.count > milestones.count }

    public var isComplete: Bool {
        hasPublishedTemplate && !templateUnavailable && applicableCount > 0 && approvedCount == applicableCount
    }

    public func title(for stage: JourneyStage) -> String? {
        nodes.first { $0.stage == stage }?.title
    }

    public init(milestones records: [Milestone], template: JourneyTemplate? = nil, templateUnavailable: Bool = false) {
        self.templateUnavailable = templateUnavailable
        self.hasPublishedTemplate = template?.publishedAt != nil
        let ordered = records.sorted {
            let left = JourneyStage.defaults.firstIndex(of: $0.stage) ?? .max
            let right = JourneyStage.defaults.firstIndex(of: $1.stage) ?? .max
            if left != right { return left < right }
            if $0.dueAt != $1.dueAt { return ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
            return $0.id < $1.id
        }
        if let template {
            let byStage = Dictionary(grouping: ordered, by: \.stage)
            nodes = template.stages.enumerated().map { index, definition in
                let title = definition.title?.trimmingCharacters(in: .whitespacesAndNewlines)
                let milestone = byStage[definition.stage]?.first
                return Node(stage: definition.stage, id: definition.stage.rawValue, index: index, title: title == "" ? nil : title,
                            dueDate: milestone?.dueAt ?? definition.dueDate, milestone: milestone,
                            submissionRequirements: definition.submissionRequirements?.first?.isRequired != nil ? definition.submissionRequirements : nil)
            }
        } else {
            // Legacy projects with no readable template retain their assigned records.
            nodes = ordered.enumerated().map { index, record in
                Node(stage: record.stage, id: record.id, index: index, title: nil, dueDate: record.dueAt, milestone: record, submissionRequirements: nil)
            }
        }
        milestones = nodes.compactMap(\.milestone)
        applicableCount = nodes.filter { $0.milestone?.status != .notApplicable }.count
        approvedCount = milestones.filter { $0.status == .approved }.count
        current = milestones.first {
            $0.status == .inProgress || $0.status == .pendingReview || $0.status == .changesRequested
        } ?? milestones.first { $0.status == .upcoming }
    }
}

extension JourneyTimeline {
    /// Only deadlines the student can act on should prompt the team.
    public func urgentCheckpoint(at now: Date, calendar: Calendar = .current) -> (node: Node, days: Int)? {
        guard let current, current.status != .pendingReview,
              let node = nodes.first(where: { $0.milestone?.id == current.id }),
              let due = node.dueDate,
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                 to: calendar.startOfDay(for: due)).day,
              days <= 3 else { return nil }
        return (node, days)
    }
}

extension JourneyTimeline {
    public enum StudentAction: Equatable, Sendable {
        case revise, overdue, dueSoon
    }

    public func studentAction(at date: Date) -> StudentAction? {
        if current?.status == .changesRequested { return .revise }
        guard let urgent = urgentCheckpoint(at: date) else { return nil }
        return urgent.days < 0 ? .overdue : .dueSoon
    }
}

public extension JourneyStage {
    // Proposal and Reflection 1 can be started together.
    var submissionPrerequisite: JourneyStage? {
        guard let index = Self.defaults.firstIndex(of: self), index >= 2 else { return nil }
        return Self.defaults[index - 1]
    }
}

public extension JourneyTimeline {
    func submittedPrerequisite(for milestone: Milestone) -> Milestone? {
        guard let stage = milestone.stage.submissionPrerequisite else { return nil }
        return milestones.first {
            $0.stage == stage && $0.projectID == milestone.projectID && $0.studentID == milestone.studentID &&
            [.pendingReview, .approved, .changesRequested, .notApplicable].contains($0.status)
        }
    }

    func canSubmit(_ milestone: Milestone) -> Bool {
        JourneyStage.defaults.contains(milestone.stage) &&
        [.upcoming, .inProgress, .changesRequested].contains(milestone.status) &&
        (milestone.stage.submissionPrerequisite == nil || submittedPrerequisite(for: milestone) != nil)
    }
}
