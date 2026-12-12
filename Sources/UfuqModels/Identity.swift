import Foundation

public enum UserRole: String, Codable, Sendable { case student, supervisor, industryPartner, coordinator }
public enum AccountStatus: String, Codable, Sendable { case pending, active, suspended }
public enum SkillCluster: String, Codable, CaseIterable, Sendable {
    case communication, teamwork, problemSolving, planningAndOrganization
    case learning, initiativeAndEnterprise, selfManagement, technology
}

/// ID is the Firebase Authentication UID. Roles are assigned by trusted staff.
public struct UserAccount: Codable, Identifiable, Sendable {
    public var id: String
    public var displayName: String
    public var email: String
    public var roles: [UserRole]
    public var status: AccountStatus
    public var avatar: CloudinaryImage?
    public var createdAt: Date
    public var updatedAt: Date
    public init(
        id: String,
        displayName: String,
        email: String,
        roles: [UserRole],
        status: AccountStatus,
        avatar: CloudinaryImage?,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.displayName = displayName
        self.email = email
        self.roles = roles
        self.status = status
        self.avatar = avatar
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// ID matches the student's authentication UID. Self-reported skills are not verified evidence.
public struct StudentProfile: Codable, Identifiable, Sendable {
    public var id: String
    public var studentNumber: String
    public var programme: String
    public var cohortID: String
    public var contactEmail: String
    public var introduction: String
    public var interests: [String]
    public var skills: [SkillCluster]
    public var developmentGoal: SkillCluster?
    public var cv: DocumentReference?
    public var recommendationConsent: Bool
    public var updatedAt: Date
    public var githubURL: String?
    public var linkedInURL: String?
    public init(
        id: String,
        studentNumber: String,
        programme: String,
        cohortID: String,
        contactEmail: String,
        introduction: String,
        interests: [String],
        skills: [SkillCluster],
        developmentGoal: SkillCluster?,
        cv: DocumentReference?,
        recommendationConsent: Bool,
        updatedAt: Date,
        githubURL: String? = nil,
        linkedInURL: String? = nil
    ) {
        self.id = id
        self.studentNumber = studentNumber
        self.programme = programme
        self.cohortID = cohortID
        self.contactEmail = contactEmail
        self.introduction = introduction
        self.interests = interests
        self.skills = skills
        self.developmentGoal = developmentGoal
        self.cv = cv
        self.recommendationConsent = recommendationConsent
        self.updatedAt = updatedAt
        self.githubURL = githubURL
        self.linkedInURL = linkedInURL
    }
}

/// Store media metadata only, never image bytes or Cloudinary secrets.
public struct CloudinaryImage: Codable, Sendable, Equatable {
    public var publicID: String
    public var secureURL: URL
    public var version: Int
    public var width: Int
    public var height: Int
    public init(
        publicID: String,
        secureURL: URL,
        version: Int,
        width: Int,
        height: Int
    ) {
        self.publicID = publicID
        self.secureURL = secureURL
        self.version = version
        self.width = width
        self.height = height
    }
}

/// CV metadata supports legacy private objects and link-accessible Cloudinary PDFs.
public struct DocumentReference: Codable, Sendable {
    public var id: String
    public var storagePath: String
    public var downloadURL: URL?
    public var fileName: String
    public var contentType: String
    public var byteCount: Int
    public var uploadedBy: String
    public var uploadedAt: Date
    public init(
        id: String,
        storagePath: String,
        fileName: String,
        contentType: String,
        byteCount: Int,
        uploadedBy: String,
        uploadedAt: Date,
        downloadURL: URL? = nil
    ) {
        self.id = id
        self.storagePath = storagePath
        self.downloadURL = downloadURL
        self.fileName = fileName
        self.contentType = contentType
        self.byteCount = byteCount
        self.uploadedBy = uploadedBy
        self.uploadedAt = uploadedAt
    }
}
