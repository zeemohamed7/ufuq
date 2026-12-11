import Foundation

/// Public cover assets only; private CVs and other Cloudinary folders are excluded.
public enum OpportunityCoverPolicy {
    public static let cloudName = "hkzrvbvf"
    public static let uploadPreset = "ufuq_opportunity_covers"

    public static func isValid(_ image: CloudinaryImage) -> Bool {
        guard image.publicID.range(of: "^opportunity-covers/[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil,
              image.version > 0, image.width > 0, image.height > 0,
              image.width <= 1600, image.height <= 1600 else { return false }
        return image.secureURL.absoluteString == "https://res.cloudinary.com/\(cloudName)/image/upload/v\(image.version)/\(image.publicID).jpg"
    }
}
