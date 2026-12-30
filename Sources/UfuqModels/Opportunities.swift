import Foundation

public enum WorkingArrangement: String, Codable, Sendable { case onsite, hybrid, remote }
public enum OpportunityStatus: String, Codable, Sendable { case draft, published, closed }
public enum ApplicationStatus: String, Codable, Sendable {
    case draft, submitted, reviewing, shortlisted, offered, accepted, rejected, declined, withdrawn
}

public struct Opportunity: Codable, Identifiable, Sendable {
    public var id: String
    public var publisherID: String
    public var contactIDs: [String]?

    public func canManagePosting(_ uid: String?) -> Bool {
        guard let uid, !uid.isEmpty else { return false }
        return publisherID == uid || contactIDs?.contains(uid) == true
    }

    public var title: String
    public var organizationName: String
    public var description: String
    public var objectives: String?
    public var deliverables: String?
    public var location: String
    public var arrangement: WorkingArrangement
    public var startDate: Date?
    public var endDate: Date?
    public var applicationDeadline: Date?
    public var capacity: Int?
    public var eligibility: String
    public var cvRequired: Bool
    public var supervisorID: String?
    public var skillClusters: [SkillCluster]
    public var coverImage: CloudinaryImage?
    public var status: OpportunityStatus
    public var createdAt: Date
    public var updatedAt: Date
    public init(
        id: String,
        publisherID: String,
        title: String,
        organizationName: String,
        description: String,
        location: String,
        arrangement: WorkingArrangement,
        startDate: Date?,
        endDate: Date?,
        applicationDeadline: Date?,
        capacity: Int?,
        eligibility: String,
        cvRequired: Bool,
        supervisorID: String?,
        skillClusters: [SkillCluster],
        coverImage: CloudinaryImage?,
        status: OpportunityStatus,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.publisherID = publisherID
        self.title = title
        self.organizationName = organizationName
        self.description = description
        self.location = location
        self.arrangement = arrangement
        self.startDate = startDate
        self.endDate = endDate
        self.applicationDeadline = applicationDeadline
        self.capacity = capacity
        self.eligibility = eligibility
        self.cvRequired = cvRequired
        self.supervisorID = supervisorID
        self.skillClusters = skillClusters
        self.coverImage = coverImage
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public extension Opportunity {
    /// Returns `true` while the listing is published and its application deadline has not passed.
    func isOpenForApplications(at date: Date = Date()) -> Bool {
        status == .published && (applicationDeadline.map { $0 > date } ?? true)
    }
}

/// Capture the exact profile/CV shared at submission, so later edits do not change an application.
public struct ApplicantSnapshot: Codable, Sendable {
    public var displayName: String
    public var programme: String
    public var skills: [SkillCluster]
    public var cv: DocumentReference?
    public init(
        displayName: String,
        programme: String,
        skills: [SkillCluster],
        cv: DocumentReference?
    ) {
        self.displayName = displayName
        self.programme = programme
        self.skills = skills
        self.cv = cv
    }
}

public struct PlacementOffer: Codable, Sendable {
    public static let maximumTermsLength = 5_000
    public var terms: String
    public var responseDeadline: Date

    public init(terms: String, responseDeadline: Date) {
        self.terms = terms.trimmingCharacters(in: .whitespacesAndNewlines)
        self.responseDeadline = responseDeadline
    }

    public func isValid(at date: Date) -> Bool {
        let length = terms.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        return length > 0 && length <= Self.maximumTermsLength && responseDeadline > date
    }
}

public struct Application: Codable, Identifiable, Sendable {
    public var id: String
    public var opportunityID: String
    public var studentID: String
    public var snapshot: ApplicantSnapshot?
    public var offer: PlacementOffer?
    public var offerSeatReserved: Bool?
    public var motivation: String
    public var relevantExperience: String
    public var consentedAt: Date?
    public var eligibilityConfirmed: Bool?
    public var status: ApplicationStatus
    public var submittedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date
    public init(
        id: String,
        opportunityID: String,
        studentID: String,
        snapshot: ApplicantSnapshot?,
        motivation: String,
        relevantExperience: String,
        consentedAt: Date?,
        status: ApplicationStatus,
        submittedAt: Date?,
        createdAt: Date,
        updatedAt: Date,
        eligibilityConfirmed: Bool? = nil,
        offer: PlacementOffer? = nil,
        offerSeatReserved: Bool? = nil
    ) {
        self.id = id
        self.opportunityID = opportunityID
        self.studentID = studentID
        self.snapshot = snapshot
        self.offer = offer
        self.offerSeatReserved = offerSeatReserved
        self.motivation = motivation
        self.relevantExperience = relevantExperience
        self.consentedAt = consentedAt
        self.eligibilityConfirmed = eligibilityConfirmed
        self.status = status
        self.submittedAt = submittedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Private reviewer data belongs in a separate protected document, not the student-readable application.
public struct ApplicationReview: Codable, Identifiable, Sendable {
    public static let maximumNoteLength = 5_000
    public var id: String
    public var applicationID: String
    public var reviewerID: String
    public var internalNote: String
    public var createdAt: Date
    public var updatedAt: Date?
    public init(
        id: String,
        applicationID: String,
        reviewerID: String,
        internalNote: String,
        createdAt: Date,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.applicationID = applicationID
        self.reviewerID = reviewerID
        self.internalNote = internalNote
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ApplicationEvent: Codable, Identifiable, Sendable {
    public var id: String
    public var applicationID: String
    public var status: ApplicationStatus
    public var actorID: String
    public var studentVisibleMessage: String?
    public var createdAt: Date
    public init(
        id: String,
        applicationID: String,
        status: ApplicationStatus,
        actorID: String,
        studentVisibleMessage: String?,
        createdAt: Date
    ) {
        self.id = id
        self.applicationID = applicationID
        self.status = status
        self.actorID = actorID
        self.studentVisibleMessage = studentVisibleMessage
        self.createdAt = createdAt
    }
}
