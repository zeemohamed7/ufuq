import Foundation

public struct SavedOpportunity: Codable, Identifiable, Sendable {
    public var id: String
    public var studentID: String
    public var opportunityID: String
    public var createdAt: Date
    public init(
        id: String,
        studentID: String,
        opportunityID: String,
        createdAt: Date
    ) {
        self.id = id
        self.studentID = studentID
        self.opportunityID = opportunityID
        self.createdAt = createdAt
    }
}
public enum NotificationDestination: String, Codable, Sendable {
    case opportunity, application, project, milestone, submission, meeting, blockerMessage, clpStructure
}
public struct AppNotification: Codable, Identifiable, Sendable {
    public var id: String
    public var recipientID: String
    public var title: String
    public var message: String
    public var destination: NotificationDestination
    public var recordID: String
    public var createdAt: Date
    public var readAt: Date?
    public var blockerID: String?
    public var coordinatorID: String?
    public init(
        id: String,
        recipientID: String,
        title: String,
        message: String,
        destination: NotificationDestination,
        recordID: String,
        createdAt: Date,
        readAt: Date?,
        blockerID: String? = nil,
        coordinatorID: String? = nil
    ) {
        self.id = id
        self.recipientID = recipientID
        self.title = title
        self.message = message
        self.destination = destination
        self.recordID = recordID
        self.createdAt = createdAt
        self.readAt = readAt
        self.blockerID = blockerID
        self.coordinatorID = coordinatorID
    }
}
public enum AchievementKind: String, Codable, CaseIterable, Sendable {
    case firstProjectCompleted, researchContributor, industryExperience, teamCollaborator, milestoneMaster
}
public struct EarnedAchievement: Codable, Identifiable, Sendable {
    public var id: String
    public var studentID: String
    public var kind: AchievementKind
    public var projectID: String
    public var supportingReviewIDs: [String]
    public var awardedAt: Date
    public init(
        id: String,
        studentID: String,
        kind: AchievementKind,
        projectID: String,
        supportingReviewIDs: [String],
        awardedAt: Date
    ) {
        self.id = id
        self.studentID = studentID
        self.kind = kind
        self.projectID = projectID
        self.supportingReviewIDs = supportingReviewIDs
        self.awardedAt = awardedAt
    }
}
public struct OpportunityRecommendation: Codable, Identifiable, Sendable {
    public var id: String
    public var studentID: String
    public var opportunityID: String
    public var reasons: [String]
    public var generatedAt: Date
    public var dismissedAt: Date?
    public init(
        id: String,
        studentID: String,
        opportunityID: String,
        reasons: [String],
        generatedAt: Date,
        dismissedAt: Date?
    ) {
        self.id = id
        self.studentID = studentID
        self.opportunityID = opportunityID
        self.reasons = reasons
        self.generatedAt = generatedAt
        self.dismissedAt = dismissedAt
    }
}
