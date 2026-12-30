import Foundation

public struct ProjectFile: Identifiable, Sendable {
    public let id: String
    public let fileName: String
    public let byteCount: Int
    public let uploadedBy: String
    public let uploaderName: String
    public let uploadedAt: Date

    public init(id: String, fileName: String, byteCount: Int, uploadedBy: String, uploaderName: String, uploadedAt: Date) {
        self.id = id
        self.fileName = fileName
        self.byteCount = byteCount
        self.uploadedBy = uploadedBy
        self.uploaderName = uploaderName
        self.uploadedAt = uploadedAt
    }

    public static func validName(_ name: String) -> Bool {
        name.unicodeScalars.count <= 255 && name.count > 4 && name.lowercased().hasSuffix(".pdf") &&
        !name.contains("/") && !name.contains("\\") && name.rangeOfCharacter(from: .controlCharacters) == nil
    }
}

extension Project {
    public func canUploadFiles(uid: String, role: UserRole) -> Bool {
        guard status == .active else { return false }
        switch role {
        case .student: return studentIDs.contains(uid)
        case .supervisor: return supervisorIDs.contains(uid)
        case .industryPartner: return industryPartnerIDs.contains(uid)
        default: return false
        }
    }
}
