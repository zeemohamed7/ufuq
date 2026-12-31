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
    public var introduction: String?
    public var email: String
    public var roles: [UserRole]
    public var status: AccountStatus
    public var avatar: CloudinaryImage?
    public var createdAt: Date
    public var updatedAt: Date
    public var academicProvisioningOperationID: String?

    private enum CodingKeys: String, CodingKey {
        case id, displayName, email, roles, status, avatar, createdAt, updatedAt
        case academicProvisioningOperationID, introduction
    }

    public init(
        id: String,
        displayName: String? = nil,
        email: String,
        roles: [UserRole],
        status: AccountStatus,
        avatar: CloudinaryImage?,
        createdAt: Date,
        updatedAt: Date,
        academicProvisioningOperationID: String? = nil,
        introduction: String? = nil
    ) {
        self.introduction = introduction
        self.id = id
        let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayName = name.flatMap { $0.isEmpty ? nil : $0 } ?? email
        self.email = email
        self.roles = roles
        self.status = status
        self.avatar = avatar
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.academicProvisioningOperationID = academicProvisioningOperationID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        introduction = try container.decodeIfPresent(String.self, forKey: .introduction)
        id = try container.decode(String.self, forKey: .id)
        email = try container.decode(String.self, forKey: .email)
        let savedName = try container.decodeIfPresent(String.self, forKey: .displayName)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        displayName = savedName.flatMap { $0.isEmpty ? nil : $0 } ?? email
        roles = try container.decode([UserRole].self, forKey: .roles)
        status = try container.decode(AccountStatus.self, forKey: .status)
        avatar = try container.decodeIfPresent(CloudinaryImage.self, forKey: .avatar)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        academicProvisioningOperationID = try container.decodeIfPresent(
            String.self, forKey: .academicProvisioningOperationID
        )
    }
}

/// ID matches the student's authentication UID. Self-reported skills are not verified evidence.
public struct StudentProfile: Codable, Identifiable, Sendable {
    public var id: String
    public var studentNumber: String?
    public var programme: String
    public var programmeID: String?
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
        studentNumber: String? = nil,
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
        programmeID: String? = nil,
        githubURL: String? = nil,
        linkedInURL: String? = nil
    ) {
        self.id = id
        self.studentNumber = studentNumber
        self.programme = programme
        self.programmeID = programmeID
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

public struct Programme: Codable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var isActive: Bool
    public var isDemonstration: Bool?
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String, name: String, isActive: Bool, isDemonstration: Bool? = nil,
                createdAt: Date, updatedAt: Date) {
        self.id = id
        self.name = name
        self.isActive = isActive
        self.isDemonstration = isDemonstration
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct Cohort: Codable, Identifiable, Sendable {
    public var id: String
    public var programmeID: String
    public var name: String
    public var academicYear: String
    public var isActive: Bool
    public var createdBy: String
    public var updatedBy: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String, programmeID: String, name: String, academicYear: String,
                isActive: Bool, createdBy: String, updatedBy: String,
                createdAt: Date, updatedAt: Date) {
        self.id = id
        self.programmeID = programmeID
        self.name = name
        self.academicYear = academicYear
        self.isActive = isActive
        self.createdBy = createdBy
        self.updatedBy = updatedBy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct CoordinatorAccess: Codable, Identifiable, Sendable {
    public var id: String
    public var cohortIDs: [String]
    public var programmeIDs: [String]?
    public var programmeID: String?

    /// Legacy grants retain only their first programme until migrated by trusted staff.
    public var assignedProgrammeID: String? { programmeID ?? programmeIDs?.first }

    public init(id: String, cohortIDs: [String], programmeIDs: [String]? = nil, programmeID: String? = nil) {
        self.id = id
        self.cohortIDs = cohortIDs
        self.programmeIDs = programmeIDs
        self.programmeID = programmeID
    }
}

/// Protected university registry record keyed by normalized email. `id` is the existing Auth UID.
public struct UniversityAccountRegistryEntry: Codable, Identifiable, Sendable {
    public var id: String
    public var normalizedEmail: String
    public var permittedRole: UserRole
    public var isEnabled: Bool
    public var displayName: String

    public init(id: String, normalizedEmail: String, permittedRole: UserRole, isEnabled: Bool,
                displayName: String) {
        self.id = id
        self.normalizedEmail = normalizedEmail
        self.permittedRole = permittedRole
        self.isEnabled = isEnabled
        self.displayName = displayName
    }
}

public struct AcademicDirectoryEntry: Codable, Identifiable, Sendable {
    public var studentNumber: String?

    public var universityStudentNumber: String? {
        guard role == .student, let value = studentNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty, value != id else { return nil }
        return value
    }

    public var id: String
    public var cohortID: String
    public var role: UserRole
    public var email: String
    public var displayName: String
    public var accountStatus: AccountStatus
    public var programmeID: String
    public var updatedAt: Date

    public init(id: String, cohortID: String, role: UserRole, email: String,
                displayName: String, accountStatus: AccountStatus,
                programmeID: String, updatedAt: Date) {
        self.id = id
        self.cohortID = cohortID
        self.role = role
        self.email = email
        self.displayName = displayName
        self.accountStatus = accountStatus
        self.programmeID = programmeID
        self.updatedAt = updatedAt
    }

    public static func activeUniqueAccounts(
        _ entries: [AcademicDirectoryEntry],
        activeIDsByCohort: [String: Set<String>]
    ) -> [AcademicDirectoryEntry] {
        AcademicDirectoryAccount.grouped(entries, activeIDsByCohort: activeIDsByCohort)
            .filter(\.isActive).map(\.entry)
    }
}

public struct AcademicDirectoryAccount: Identifiable, Sendable {
    public let entry: AcademicDirectoryEntry
    public let cohortEntries: [AcademicDirectoryEntry]
    public let isActive: Bool
    public var id: String { entry.id }

    public static func grouped(
        _ entries: [AcademicDirectoryEntry],
        activeIDsByCohort: [String: Set<String>]
    ) -> [AcademicDirectoryAccount] {
        Dictionary(grouping: entries, by: \.id).values.compactMap { records in
            let sorted = records.sorted { $0.cohortID < $1.cohortID }
            guard let first = sorted.first else { return nil }
            let active = sorted.first {
                $0.accountStatus == .active && activeIDsByCohort[$0.cohortID]?.contains($0.id) == true
            }
            return AcademicDirectoryAccount(entry: active ?? first, cohortEntries: sorted, isActive: active != nil)
        }.sorted {
            let comparison = $0.entry.displayName.localizedCaseInsensitiveCompare($1.entry.displayName)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }
}

public enum StudentEnrollmentStatus: String, Codable, Sendable {
    case active, inactive, withdrawn
}

public struct StudentEnrollment: Codable, Identifiable, Sendable {
    public var id: String
    public var studentID: String
    public var programmeID: String
    public var cohortID: String
    public var status: StudentEnrollmentStatus
    public var academicSupervisorID: String?
    public var academicSupervisorName: String?
    public var academicStudentName: String?
    public var createdBy: String
    public var updatedBy: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String, studentID: String, programmeID: String, cohortID: String,
                status: StudentEnrollmentStatus, createdBy: String, updatedBy: String,
                createdAt: Date, updatedAt: Date) {
        self.id = id
        self.studentID = studentID
        self.programmeID = programmeID
        self.cohortID = cohortID
        self.status = status
        self.createdBy = createdBy
        self.updatedBy = updatedBy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum SupervisorParticipationStatus: String, Codable, Sendable {
    case active, inactive
}

public struct SupervisorParticipation: Codable, Identifiable, Sendable {
    public var id: String
    public var supervisorID: String
    public var cohortID: String
    public var status: SupervisorParticipationStatus
    public var createdBy: String
    public var updatedBy: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String, supervisorID: String, cohortID: String,
                status: SupervisorParticipationStatus, createdBy: String,
                updatedBy: String, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.supervisorID = supervisorID
        self.cohortID = cohortID
        self.status = status
        self.createdBy = createdBy
        self.updatedBy = updatedBy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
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

/// Academic loads are independent of project membership and project workload.
public struct AcademicSupervisorPool: Sendable {
    private var loads: [String: Int]
    private var assignments: [String: String]

    public init(eligible: Set<String>, existing: [String: String]) {
        loads = Dictionary(uniqueKeysWithValues: eligible.map { ($0, 0) })
        assignments = existing.filter { $0.key != $0.value && eligible.contains($0.value) }
        for id in assignments.values { loads[id, default: 0] += 1 }
    }

    public mutating func assign(studentID: String) -> String? {
        if let current = assignments[studentID] { return current }
        guard let next = loads.filter({ $0.key != studentID }).min(by: {
            ($0.value, $0.key) < ($1.value, $1.key)
        })?.key else { return nil }
        assignments[studentID] = next
        loads[next, default: 0] += 1
        return next
    }
}
