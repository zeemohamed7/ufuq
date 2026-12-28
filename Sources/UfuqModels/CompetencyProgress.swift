import Foundation

public extension SkillCluster {
    /// Display title matching the Figma Horizon, Constellations, and Skill Details screens.
    var horizonTitle: String {
        switch self {
        case .communication: "Communication"
        case .teamwork: "Teamwork"
        case .problemSolving: "Problem Solving"
        case .planningAndOrganization: "Planning & Organization"
        case .learning: "Learning"
        case .initiativeAndEnterprise: "Initiative & Enterprise"
        case .selfManagement: "Self Management"
        case .technology: "Technology"
        }
    }

    var defaultNextGoal: String {
        switch self {
        case .communication:
            "Present to an industry audience. Prepare a 90-second update and explain one test result."
        case .teamwork:
            "Co-author a shared update or host a team meeting with clearly agreed member roles."
        case .problemSolving:
            "Document a challenge you faced, compare options, and submit a checkpoint progress review."
        case .planningAndOrganization:
            "Keep your upcoming CLP milestones on schedule with scoped deliverables and clear next steps."
        case .learning:
            "Capture what you researched, tested, and applied in your next biweekly reflection."
        case .initiativeAndEnterprise:
            "Apply supervisor feedback proactively and highlight improvements you initiated."
        case .selfManagement:
            "Complete your alignment check-in on time and review weekly progress commitments."
        case .technology:
            "Demonstrate your prototype, technical implementation, and verification results in your deliverables."
        }
    }
}

public enum SkillEvidenceStatus: String, Codable, Hashable, Sendable {
    case verified
    case pending

    public var label: String {
        switch self {
        case .verified: "Verified"
        case .pending: "Pending"
        }
    }
}

public enum SkillEvidenceSource: String, Codable, Hashable, Sendable {
    case review
    case reflection
    case milestone
    case meeting
    case revision
    case achievement

    public var label: String {
        switch self {
        case .review: "Supervisor review"
        case .reflection: "Reflection"
        case .milestone: "CLP milestone"
        case .meeting: "Meeting record"
        case .revision: "Revision initiative"
        case .achievement: "Achievement"
        }
    }
}

public struct SkillEvidenceItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let skill: SkillCluster
    public let title: String
    public let detail: String
    public let projectTitle: String
    public let stageLabel: String?
    public let status: SkillEvidenceStatus
    public let source: SkillEvidenceSource
    public let recordedAt: Date

    public init(
        id: String,
        skill: SkillCluster,
        title: String,
        detail: String,
        projectTitle: String,
        stageLabel: String?,
        status: SkillEvidenceStatus,
        source: SkillEvidenceSource,
        recordedAt: Date
    ) {
        self.id = id
        self.skill = skill
        self.title = title
        self.detail = detail
        self.projectTitle = projectTitle
        self.stageLabel = stageLabel
        self.status = status
        self.source = source
        self.recordedAt = recordedAt
    }

    public var summaryLine: String {
        "\(status.label) · \(title)"
    }
}

public struct CompetencySummary: Identifiable, Hashable, Sendable {
    public var id: SkillCluster { skill }
    public let skill: SkillCluster
    public let verifiedCount: Int
    public let pendingCount: Int
    public let evidence: [SkillEvidenceItem]
    public let nextGoal: String
    public let isGrowthArea: Bool

    public var totalEvidenceCount: Int { verifiedCount + pendingCount }

    public var horizonHeadline: String {
        if let latestVerified = evidence.first(where: { $0.status == .verified }) {
            return latestVerified.title
        }
        if let latestPending = evidence.first(where: { $0.status == .pending }) {
            return latestPending.title
        }
        return "No evidence yet"
    }

    public var evidenceCountText: String {
        "\(totalEvidenceCount) evidence \(totalEvidenceCount == 1 ? "item" : "items")"
    }

    public var constellationStatusText: String {
        if verifiedCount > 0 && pendingCount > 0 {
            return "\(verifiedCount) verified · \(pendingCount) pending"
        }
        if verifiedCount > 0, let firstVerified = evidence.first(where: { $0.status == .verified }) {
            return "\(verifiedCount) verified · \(firstVerified.title)"
        }
        if pendingCount > 0, let firstPending = evidence.first(where: { $0.status == .pending }) {
            return "\(pendingCount) pending · \(firstPending.title)"
        }
        return "Next goal"
    }

    public init(
        skill: SkillCluster,
        verifiedCount: Int,
        pendingCount: Int,
        evidence: [SkillEvidenceItem],
        nextGoal: String,
        isGrowthArea: Bool
    ) {
        self.skill = skill
        self.verifiedCount = verifiedCount
        self.pendingCount = pendingCount
        self.evidence = evidence
        self.nextGoal = nextGoal
        self.isGrowthArea = isGrowthArea
    }
}

public struct HorizonProgressSnapshot: Equatable, Sendable {
    public let competencies: [CompetencySummary]
    public let verifiedCompetencyCount: Int
    public let totalCompetenciesCount: Int
    public let totalVerifiedEvidenceCount: Int
    public let totalPendingEvidenceCount: Int
    public let allEvidence: [SkillEvidenceItem]

    public var homeSummaryText: String {
        if totalVerifiedEvidenceCount > 0 {
            return "\(verifiedCompetencyCount) of \(totalCompetenciesCount) skills verified · \(totalVerifiedEvidenceCount) evidence \(totalVerifiedEvidenceCount == 1 ? "item" : "items")"
        }
        if totalPendingEvidenceCount > 0 {
            return "\(totalPendingEvidenceCount) evidence \(totalPendingEvidenceCount == 1 ? "item" : "items") awaiting review"
        }
        return "No validated skills to show yet"
    }

    public static let empty = HorizonProgressSnapshot(
        competencies: SkillCluster.allCases.map {
            CompetencySummary(
                skill: $0,
                verifiedCount: 0,
                pendingCount: 0,
                evidence: [],
                nextGoal: $0.defaultNextGoal,
                isGrowthArea: false
            )
        },
        verifiedCompetencyCount: 0,
        totalCompetenciesCount: SkillCluster.allCases.count,
        totalVerifiedEvidenceCount: 0,
        totalPendingEvidenceCount: 0,
        allEvidence: []
    )

    public init(
        competencies: [CompetencySummary],
        verifiedCompetencyCount: Int,
        totalCompetenciesCount: Int,
        totalVerifiedEvidenceCount: Int,
        totalPendingEvidenceCount: Int,
        allEvidence: [SkillEvidenceItem]
    ) {
        self.competencies = competencies
        self.verifiedCompetencyCount = verifiedCompetencyCount
        self.totalCompetenciesCount = totalCompetenciesCount
        self.totalVerifiedEvidenceCount = totalVerifiedEvidenceCount
        self.totalPendingEvidenceCount = totalPendingEvidenceCount
        self.allEvidence = allEvidence
    }
}

/// Computes verified and pending competency evidence strictly from approved/submitted CLP records.
/// Self-reported profile skills never count as verified evidence.
public enum CompetencyProgressBuilder {
    public static func build(
        studentID: String? = nil,
        projects: [Project],
        timelinesByProjectID: [String: JourneyTimeline],
        submissions: [ProgressSubmission],
        reviews: [SubmissionReview],
        meetingRequests: [MeetingRequest],
        teamMeetings: [ProjectMeeting],
        attendanceByMeeting: [String: MeetingAttendance] = [:],
        profile: StudentProfile? = nil,
        now: Date = .now
    ) -> HorizonProgressSnapshot {
        let projectsByID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        let milestonesByID = Dictionary(
            uniqueKeysWithValues: timelinesByProjectID.values.flatMap(\.milestones).map { ($0.id, $0) }
        )
        let submissionsByID = Dictionary(uniqueKeysWithValues: submissions.map { ($0.id, $0) })
        let reviewsBySubmissionID = Dictionary(grouping: reviews, by: \.submissionID)

        var bucket: [SkillCluster: [SkillEvidenceItem]] = [:]
        var recordedMilestoneSkills: Set<String> = []
        var seenIDs: Set<String> = []

        func append(_ item: SkillEvidenceItem, milestoneID: String? = nil) {
            guard seenIDs.insert(item.id).inserted else { return }
            bucket[item.skill, default: []].append(item)
            if let milestoneID {
                recordedMilestoneSkills.insert("\(milestoneID)|\(item.skill.rawValue)")
            }
        }

        // 1. Explicit supervisor-verified skills on approved submission reviews.
        for review in reviews where review.decision == .approved && !review.verifiedSkills.isEmpty {
            guard let submission = submissionsByID[review.submissionID], submission.submittedAt != nil,
                  studentID == nil || submission.studentID == studentID else { continue }
            let milestone = milestonesByID[submission.milestoneID]
            let project = projectsByID[submission.projectID]
            let stageName = milestone.map { stageLabel(for: $0, in: project, timelines: timelinesByProjectID) }
            let baseTitle = stageName ?? "Milestone submission"
            let feedbackNote = trimmed(review.feedback)
            let detail = feedbackNote.isEmpty
                ? "Verified by supervisor review."
                : feedbackNote
            for skill in review.verifiedSkills {
                append(
                    SkillEvidenceItem(
                        id: "review_\(review.id)_\(skill.rawValue)",
                        skill: skill,
                        title: "\(baseTitle) verification",
                        detail: detail,
                        projectTitle: project?.title ?? "CLP Project",
                        stageLabel: stageName,
                        status: .verified,
                        source: .review,
                        recordedAt: review.createdAt
                    ),
                    milestoneID: submission.milestoneID
                )
            }
        }

        // 2. Explicit skill reflections submitted on ProgressSubmission revisions.
        let latestSubmissionsByMilestone = Dictionary(grouping: submissions.filter { $0.submittedAt != nil }, by: \.milestoneID)
            .compactMapValues { group in group.max { ($0.version, $0.submittedAt ?? $0.createdAt) < ($1.version, $1.submittedAt ?? $1.createdAt) } }

        for (milestoneID, submission) in latestSubmissionsByMilestone {
            guard let skill = submission.skillCluster,
                  !recordedMilestoneSkills.contains("\(milestoneID)|\(skill.rawValue)") else { continue }
            let milestone = milestonesByID[milestoneID]
            let project = projectsByID[submission.projectID]
            if project?.status == .cancelled && milestone?.status != .approved { continue }
            // A student's own skill tag can only be pending until a review is recorded.
            guard reviewsBySubmissionID[submission.id] == nil, milestone?.status == .pendingReview,
                  studentID == nil || submission.studentID == studentID else { continue }
            let stageName = milestone.map { stageLabel(for: $0, in: project, timelines: timelinesByProjectID) }
            let reflection = trimmed(submission.skillReflection)
            let work = trimmed(submission.completedWork)
            let detail = !reflection.isEmpty ? reflection : (!work.isEmpty ? work : "Awaiting supervisor review.")
            append(
                SkillEvidenceItem(
                    id: "sub_\(submission.id)_\(skill.rawValue)",
                    skill: skill,
                    title: stageName.map { "\($0) reflection" } ?? "Skill reflection",
                    detail: detail,
                    projectTitle: project?.title ?? "CLP Project",
                    stageLabel: stageName,
                    status: .pending,
                    source: .reflection,
                    recordedAt: submission.submittedAt ?? submission.createdAt
                ),
                milestoneID: milestoneID
            )
        }

        // Attendance and awards alone never verify a skill.
        let meetings = meetingRequests.map(AttendanceMeeting.individual) + teamMeetings.map(AttendanceMeeting.team)
        for meeting in meetings {
            guard let studentID, let project = projectsByID[meeting.projectID],
                  meeting.students(in: project, at: now).contains(studentID),
                  let record = attendanceByMeeting[meeting.id], record.status == .attended,
                  record.recordedBy != studentID else { continue }
            let title: String
            switch meeting {
            case .individual(let request):
                guard request.supervisorID == record.recordedBy else { continue }
                title = "Supervisor meeting"
            case .team(let team):
                guard team.participantIDs.contains(record.recordedBy), team.canJoin(uid: record.recordedBy),
                      project.supervisorIDs.contains(record.recordedBy) else { continue }
                title = "Team meeting"
            }
            for skill in record.verifiedSkills {
                append(SkillEvidenceItem(
                    id: "\(meeting.id)/\(studentID)/\(skill.rawValue)",
                    skill: skill, title: title,
                    detail: "Verified by your supervisor for the meeting on \(meeting.startsAt.formatted(date: .abbreviated, time: .shortened)).",
                    projectTitle: project.title, stageLabel: nil, status: .verified,
                    source: .meeting, recordedAt: record.recordedAt
                ))
            }
        }

        // Build ordered summaries for all 8 employability skills.
        let summaries: [CompetencySummary] = SkillCluster.allCases.map { skill in
            let items = (bucket[skill] ?? []).sorted { lhs, rhs in
                if lhs.status != rhs.status {
                    return lhs.status == .verified
                }
                if lhs.recordedAt != rhs.recordedAt {
                    return lhs.recordedAt > rhs.recordedAt
                }
                return lhs.id < rhs.id
            }
            let verifiedCount = items.filter { $0.status == .verified }.count
            let pendingCount = items.filter { $0.status == .pending }.count
            return CompetencySummary(
                skill: skill,
                verifiedCount: verifiedCount,
                pendingCount: pendingCount,
                evidence: items,
                nextGoal: skill.defaultNextGoal,
                isGrowthArea: profile?.developmentGoal == skill
            )
        }

        let allEvidence = summaries.flatMap(\.evidence).sorted { lhs, rhs in
            if lhs.status != rhs.status {
                return lhs.status == .verified
            }
            if lhs.recordedAt != rhs.recordedAt {
                return lhs.recordedAt > rhs.recordedAt
            }
            return lhs.id < rhs.id
        }

        return HorizonProgressSnapshot(
            competencies: summaries,
            verifiedCompetencyCount: summaries.filter { $0.verifiedCount > 0 }.count,
            totalCompetenciesCount: SkillCluster.allCases.count,
            totalVerifiedEvidenceCount: allEvidence.filter { $0.status == .verified }.count,
            totalPendingEvidenceCount: allEvidence.filter { $0.status == .pending }.count,
            allEvidence: allEvidence
        )
    }

    private static func trimmed(_ value: String?) -> String {
        value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func stageDisplayName(for stage: JourneyStage) -> String {
        switch stage {
        case .launch: "Project proposal"
        case .orbit: "Biweekly reflection 1"
        case .firstContact: "First Contact"
        case .checkpoint: "Checkpoint"
        case .alignment: "Alignment"
        case .finalOrbit: "Final Orbit"
        case .landing: "Landing"
        default: "Custom stage"
        }
    }

    private static func stageLabel(
        for milestone: Milestone,
        in project: Project?,
        timelines: [String: JourneyTimeline]
    ) -> String {
        if let project,
           let customTitle = timelines[project.id]?.title(for: milestone.stage)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !customTitle.isEmpty {
            return customTitle
        }
        return stageDisplayName(for: milestone.stage)
    }
}
