import Foundation

public enum ProfilePhotoPolicy {
    public static let cloudName = OpportunityCoverPolicy.cloudName

    public static func uploadPreset(for role: UserRole) -> String? {
        switch role {
        case .student: "ufuq_student_avatar_unsigned"
        case .coordinator: "ufuq_coordinator_avatar_unsigned"
        case .supervisor: "ufuq_supervisor_avatar_unsigned"
        case .industryPartner: "ufuq_partner_avatar_unsigned"
        }
    }

    public static func isValid(_ image: CloudinaryImage, ownerID: String) -> Bool {
        let owner = NSRegularExpression.escapedPattern(for: ownerID)
        guard !ownerID.isEmpty,
              image.publicID.range(of: "^avatars/\(owner)/[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil,
              image.version > 0, image.width > 0, image.height > 0,
              image.width <= 512, image.height <= 512 else { return false }
        return image.secureURL.absoluteString == "https://res.cloudinary.com/\(cloudName)/image/upload/v\(image.version)/\(image.publicID).jpg"
    }
}
