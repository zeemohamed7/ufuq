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
    public let approvedProposal: Milestone?
    public let finalSignOffDecision: PartnerProjectDecision?
    public var finalSignOffDate: Date? { finalSignOffDecision?.createdAt }

    public func proposalAllows(_ milestone: Milestone) -> Bool {
        milestone.stage == .launch || (approvedProposal?.studentID == milestone.studentID &&
            approvedProposal?.projectID == milestone.projectID)
    }
    public var progress: Double? {
        applicableCount == 0 ? nil : Double(approvedCount) / Double(applicableCount)
    }
    public var hasUnassignedStages: Bool { nodes.count > milestones.count }

    public var isAcademicallyComplete: Bool {
        hasPublishedTemplate && !templateUnavailable && approvedProposal != nil &&
        approvedCount == applicableCount && milestones.contains { $0.stage == .landing && $0.status == .approved }
    }

    public var isComplete: Bool { isAcademicallyComplete && finalSignOffDecision != nil }

    /// Academic approval ends the student's deadline; partner decisions are a separate wait.
    public var pendingPartnerDecision: PartnerDecisionKind? {
        guard let current, current.status == .approved else { return nil }
        if current.stage == .launch, approvedProposal == nil { return .proposalApproval }
        if current.stage == .landing, finalSignOffDecision == nil { return .finalSignOff }
        return nil
    }

    public var currentNeedsStudentSubmission: Bool {
        guard let current else { return false }
        return [.upcoming, .inProgress, .changesRequested].contains(current.status)
    }


    public func title(for stage: JourneyStage) -> String? {
        nodes.first { $0.stage == stage }?.title
    }

    public init(milestones records: [Milestone], template: JourneyTemplate? = nil, templateUnavailable: Bool = false,
                partnerDecisions: [PartnerProjectDecision] = []) {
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
        func verified(_ milestone: Milestone, _ kind: PartnerDecisionKind) -> PartnerProjectDecision? {
            guard milestone.status == .approved, let id = milestone.currentSubmissionID else { return nil }
            return partnerDecisions.first {
                $0.id == id && $0.submissionID == id && $0.kind == kind &&
                $0.projectID == milestone.projectID && $0.studentID == milestone.studentID &&
                $0.milestoneID == milestone.id
            }
        }
        let launch = milestones.first { $0.stage == .launch }
        let landing = milestones.first { $0.stage == .landing }
        let proposal = launch.flatMap { verified($0, .proposalApproval)?.proposalMilestoneID == $0.id ? $0 : nil }
        approvedProposal = proposal
        let signOff = landing.flatMap { verified($0, .finalSignOff) }
        finalSignOffDecision = signOff.flatMap { receipt in
            guard let proposal, receipt.proposalMilestoneID == proposal.id,
                  receipt.studentID == proposal.studentID, receipt.projectID == proposal.projectID else { return nil }
            return receipt
        }
        if let launch, proposal == nil, launch.status != .notApplicable {
            current = launch
            return
        }
        current = milestones.first {
            $0.status == .inProgress || $0.status == .pendingReview || $0.status == .changesRequested
        } ?? milestones.first { $0.status == .upcoming } ?? (finalSignOffDecision == nil ? landing : nil)
    }
}

extension JourneyTimeline {
    /// Only deadlines the student can act on should prompt the team.
    public func urgentCheckpoint(at now: Date, calendar: Calendar = .current) -> (node: Node, days: Int)? {
        guard let current, current.status != .pendingReview, current.status != .approved,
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
    // The proposal gate applies to every later stage, independently of the previous submission.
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
        proposalAllows(milestone) && JourneyStage.defaults.contains(milestone.stage) &&
        [.upcoming, .inProgress, .changesRequested].contains(milestone.status) &&
        (milestone.stage.submissionPrerequisite == nil || submittedPrerequisite(for: milestone) != nil)
    }
}
