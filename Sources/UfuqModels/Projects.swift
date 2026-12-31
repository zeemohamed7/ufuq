import Foundation

public enum ProjectStatus: String, Codable, Sendable { case active, completed, cancelled }
/// A stable string key, independent of the title, schedule and position in a template.
public struct JourneyStage: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let launch = Self(rawValue: "launch")
    public static let orbit = Self(rawValue: "orbit")
    public static let firstContact = Self(rawValue: "firstContact")
    public static let checkpoint = Self(rawValue: "checkpoint")
    public static let alignment = Self(rawValue: "alignment")
    public static let finalOrbit = Self(rawValue: "finalOrbit")
    public static let landing = Self(rawValue: "landing")
    public static let defaults: [Self] = [.launch, .orbit, .firstContact, .checkpoint, .alignment, .finalOrbit, .landing]
}
public enum MilestoneStatus: String, Codable, Sendable {
    case upcoming, inProgress, pendingReview, changesRequested, approved, notApplicable
}
public enum ReviewDecision: String, Codable, Sendable { case approved, changesRequested }

public struct Project: Codable, Identifiable, Sendable {
    public var id: String
    public var opportunityID: String
    public var title: String
    public var studentIDs: [String]
    public var supervisorIDs: [String]
    public var supervisorAssignmentOperationID: String?
    /// Trusted display-only snapshot of assigned supervisors; private user accounts remain private.
    public var supervisorNames: [String: String]?
    public var industryPartnerIDs: [String]
    /// Display-only organization name copied from the linked opportunity and validated by Firestore rules.
    public var industryPartnerOrganizationName: String?
    public var coordinatorIDs: [String]
    public var cohortID: String
    public var journeyTemplateID: String
    public var status: ProjectStatus
    public var createdAt: Date
    public var completedAt: Date?
    public init(
        id: String,
        opportunityID: String,
        title: String,
        studentIDs: [String],
        supervisorIDs: [String],
        industryPartnerIDs: [String],
        coordinatorIDs: [String],
        cohortID: String,
        journeyTemplateID: String,
        status: ProjectStatus,
        createdAt: Date,
        completedAt: Date?,
        supervisorNames: [String: String]? = nil,
        supervisorAssignmentOperationID: String? = nil,
        industryPartnerOrganizationName: String? = nil
    ) {
        self.id = id
        self.opportunityID = opportunityID
        self.title = title
        self.studentIDs = studentIDs
        self.supervisorIDs = supervisorIDs
        self.supervisorAssignmentOperationID = supervisorAssignmentOperationID
        self.supervisorNames = supervisorNames
        self.industryPartnerIDs = industryPartnerIDs
        self.industryPartnerOrganizationName = industryPartnerOrganizationName
        self.coordinatorIDs = coordinatorIDs
        self.cohortID = cohortID
        self.journeyTemplateID = journeyTemplateID
        self.status = status
        self.createdAt = createdAt
        self.completedAt = completedAt
    }

    public func supervisorDisplayName(for uid: String) -> String? {
        guard supervisorIDs.contains(uid),
              let name = supervisorNames?[uid]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        return name
    }
}

/// One accepted application creates one membership; several memberships may share a project.
public struct ProjectMembership: Codable, Identifiable, Sendable {
    public var id: String
    public var projectID: String
    public var applicationID: String
    public var studentID: String
    public var joinedAt: Date
    public init(
        id: String,
        projectID: String,
        applicationID: String,
        studentID: String,
        joinedAt: Date
    ) {
        self.id = id
        self.projectID = projectID
        self.applicationID = applicationID
        self.studentID = studentID
        self.joinedAt = joinedAt
    }
}

public enum StageSubmissionType: String, Codable, CaseIterable, Sendable {
    case text
    case pdf
}

public struct StageSubmissionRequirement: Codable, Equatable, Sendable {
    public var title: String
    public var type: StageSubmissionType
    /// Missing in older templates, which retain their original submission policy.
    public var isRequired: Bool?
    public var optional: Bool {
        get { isRequired == false }
        set { isRequired = !newValue }
    }

    public init(title: String, type: StageSubmissionType, isRequired: Bool? = true) {
        self.title = title
        self.type = type
        self.isRequired = isRequired
    }
}

public struct StageFieldResponse: Codable, Equatable, Hashable, Sendable {
    public let title: String
    public let type: StageSubmissionType
    public let text: String
    public init(title: String, type: StageSubmissionType, text: String) {
        self.title = title; self.type = type; self.text = text
    }
}

public enum StageFieldPolicy {
    public static func isValid(requirements: [StageSubmissionRequirement], responses: [StageFieldResponse], hasPDF: Bool) -> Bool {
        guard (1...8).contains(requirements.count), requirements.count == responses.count else { return false }
        return zip(requirements, responses).allSatisfy { requirement, response in
            guard response.title == requirement.title, response.type == requirement.type else { return false }
            if requirement.type == .pdf { return response.text.isEmpty && (requirement.optional || hasPDF) }
            return response.text.count <= 5000 && (requirement.optional || !response.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}

public struct JourneyStageDefinition: Codable, Equatable, Sendable {
    public var title: String?
    public var stage: JourneyStage
    public var instructions: String
    public var requiredEvidence: [String]
    /// Absent on older versions. Labels remain in requiredEvidence for existing clients.
    public var submissionRequirements: [StageSubmissionRequirement]?

    public var resolvedSubmissionRequirements: [StageSubmissionRequirement] {
        if let submissionRequirements { return submissionRequirements }
        let type: StageSubmissionType = [.orbit, .firstContact, .checkpoint, .alignment].contains(stage) ? .text : .pdf
        return requiredEvidence.map { StageSubmissionRequirement(title: $0, type: type) }
    }
    public var daysAfterStart: Int
    public var dueDate: Date?
    public var reviewerRole: UserRole

    public static func isDueBeforeSemester(_ due: Date?, start: Date?, calendar: Calendar = .current) -> Bool {
        guard let due, let start else { return false }
        return calendar.compare(due, to: start, toGranularity: .day) == .orderedAscending
    }

    /// Undated stages do not break the order of the scheduled deadlines.
    public static func firstDeadlineConflict(in stages: [Self], calendar: Calendar = .current)
        -> (earlier: Self, later: Self)? {
        var previous: Self?
        for stage in stages {
            guard let date = stage.dueDate else { continue }
            if let previous, let prior = previous.dueDate,
               calendar.compare(date, to: prior, toGranularity: .day) != .orderedDescending {
                return (previous, stage)
            }
            previous = stage
        }
        return nil
    }

    public func hasSameSchedule(as other: Self) -> Bool {
        dueDate == other.dueDate && daysAfterStart == other.daysAfterStart
    }

    public init(
        stage: JourneyStage,
        instructions: String,
        requiredEvidence: [String],
        daysAfterStart: Int,
        reviewerRole: UserRole,
        dueDate: Date? = nil,
        title: String? = nil,
        submissionRequirements: [StageSubmissionRequirement]? = nil
    ) {
        self.submissionRequirements = submissionRequirements
        self.title = title
        self.stage = stage
        self.instructions = instructions
        self.requiredEvidence = requiredEvidence
        self.daysAfterStart = daysAfterStart
        self.dueDate = dueDate
        self.reviewerRole = reviewerRole
    }
}

/// Published versions are immutable; projects reference a specific version document.
public struct JourneyTemplate: Codable, Identifiable, Sendable {
    public var id: String
    public var cohortID: String
    public var version: Int
    public var stages: [JourneyStageDefinition]
    public var publishedAt: Date?
    public var semesterStartDate: Date?
    public var changeSummary: String?
    public var studentChangeSummary: String?

    public static func latestPublished(in cohortID: String, among templates: [Self]) -> Self? {
        templates.filter { $0.cohortID == cohortID && $0.publishedAt != nil }
            .max { $0.version < $1.version }
    }

    public static func canRestoreDraft(cohortID: String, version: Int, selected: String, published: Self?) -> Bool {
        cohortID == selected && (published == nil || published?.cohortID == selected)
            && version == (published?.version ?? 0) + 1
    }

    public init(
        id: String,
        cohortID: String,
        version: Int,
        stages: [JourneyStageDefinition],
        publishedAt: Date?,
        semesterStartDate: Date? = nil,
        changeSummary: String? = nil,
        studentChangeSummary: String? = nil
    ) {
        self.id = id
        self.cohortID = cohortID
        self.version = version
        self.stages = stages
        self.publishedAt = publishedAt
        self.semesterStartDate = semesterStartDate
        self.changeSummary = changeSummary
        self.studentChangeSummary = studentChangeSummary
    }
}

/// Milestones belong to an individual student within a project, even for group projects.
public struct Milestone: Codable, Identifiable, Sendable {
    public var id: String
    public var projectID: String
    public var studentID: String
    public var stage: JourneyStage
    public var instructions: String
    public var requiredEvidence: [String]
    public var dueAt: Date?
    public var moodleURL: URL?
    public var reviewerID: String
    public var status: MilestoneStatus
    public var exemptionReason: String?
    public var approvedAt: Date?
    public var currentSubmissionID: String?
    public var currentVersion: Int?
    public var stageIndex: Int?
    public var feedbackRecorded: Bool?
    public var hasSupervisorFeedback: Bool {
        status == .approved || status == .changesRequested || (feedbackRecorded ?? ((currentVersion ?? 0) > 1))
    }
    public init(
        id: String,
        projectID: String,
        studentID: String,
        stage: JourneyStage,
        instructions: String,
        requiredEvidence: [String],
        dueAt: Date?,
        moodleURL: URL?,
        reviewerID: String,
        status: MilestoneStatus,
        exemptionReason: String?,
        approvedAt: Date?,
        currentVersion: Int? = nil,
        stageIndex: Int? = nil,
        feedbackRecorded: Bool? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.studentID = studentID
        self.stage = stage
        self.instructions = instructions
        self.requiredEvidence = requiredEvidence
        self.dueAt = dueAt
        self.moodleURL = moodleURL
        self.reviewerID = reviewerID
        self.status = status
        self.exemptionReason = exemptionReason
        self.approvedAt = approvedAt
        self.currentVersion = currentVersion
        self.stageIndex = stageIndex
        self.feedbackRecorded = feedbackRecorded
    }
}

/// Each submitted revision is a separate immutable document; drafts may be edited.
public struct ProgressSubmission: Codable, Identifiable, Sendable {
    public var fieldResponses: [StageFieldResponse]?
    public var id: String
    public var projectID: String
    public var milestoneID: String
    public var studentID: String
    public var version: Int
    public var previousSubmissionID: String?
    public var completedWork: String
    public var nextAction: String
    public var individualContribution: String
    public var evidence: [DocumentReference]
    public var images: [CloudinaryImage]
    public var skillCluster: SkillCluster?
    public var skillReflection: String?
    public var submittedAt: Date?
    public var createdAt: Date
    public init(
        id: String,
        projectID: String,
        milestoneID: String,
        studentID: String,
        version: Int,
        previousSubmissionID: String?,
        completedWork: String,
        nextAction: String,
        individualContribution: String,
        evidence: [DocumentReference],
        images: [CloudinaryImage],
        skillCluster: SkillCluster?,
        skillReflection: String?,
        submittedAt: Date?,
        createdAt: Date,
        fieldResponses: [StageFieldResponse]? = nil
    ) {
        self.fieldResponses = fieldResponses
        self.id = id
        self.projectID = projectID
        self.milestoneID = milestoneID
        self.studentID = studentID
        self.version = version
        self.previousSubmissionID = previousSubmissionID
        self.completedWork = completedWork
        self.nextAction = nextAction
        self.individualContribution = individualContribution
        self.evidence = evidence
        self.images = images
        self.skillCluster = skillCluster
        self.skillReflection = skillReflection
        self.submittedAt = submittedAt
        self.createdAt = createdAt
    }
}

public struct SubmissionReview: Codable, Identifiable, Sendable {
    public var id: String
    public var submissionID: String
    public var reviewerID: String
    public var decision: ReviewDecision
    public var feedback: String
    public var requestedChanges: [String]
    public var verifiedSkills: [SkillCluster]
    public var createdAt: Date
    public init(
        id: String,
        submissionID: String,
        reviewerID: String,
        decision: ReviewDecision,
        feedback: String,
        requestedChanges: [String],
        verifiedSkills: [SkillCluster],
        createdAt: Date
    ) {
        self.id = id
        self.submissionID = submissionID
        self.reviewerID = reviewerID
        self.decision = decision
        self.feedback = feedback
        self.requestedChanges = requestedChanges
        self.verifiedSkills = verifiedSkills
        self.createdAt = createdAt
    }
}

public enum JourneyProgress {
    /// Pass only one student's milestones for one project. Nil means no applicable stages.
    public static func fraction(for milestones: [Milestone]) -> Double? {
        let applicable = milestones.filter { $0.status != .notApplicable }
        guard !applicable.isEmpty else { return nil }
        return Double(applicable.filter { $0.status == .approved }.count) / Double(applicable.count)
    }
}
