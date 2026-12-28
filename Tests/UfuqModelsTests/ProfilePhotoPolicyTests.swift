import Foundation
import Testing
import UfuqModels

private func photo(_ owner: String) -> CloudinaryImage {
    let id = "avatars/\(owner)/photo-1"
    return CloudinaryImage(publicID: id,
        secureURL: URL(string: "https://res.cloudinary.com/\(ProfilePhotoPolicy.cloudName)/image/upload/v1/\(id).jpg")!,
        version: 1, width: 512, height: 512)
}

@Test func profilePhotoPresetsAreRoleSpecific() {
    #expect(ProfilePhotoPolicy.uploadPreset(for: .student) == "ufuq_student_avatar_unsigned")
    #expect(ProfilePhotoPolicy.uploadPreset(for: .coordinator) == "ufuq_coordinator_avatar_unsigned")
    #expect(ProfilePhotoPolicy.uploadPreset(for: .supervisor) == "ufuq_supervisor_avatar_unsigned")
    #expect(ProfilePhotoPolicy.uploadPreset(for: .industryPartner) == "ufuq_partner_avatar_unsigned")
}

@Test func profilePhotosRequireOwnedIDsAndExactPublicDeliveryURLs() {
    let image = photo("student")
    #expect(ProfilePhotoPolicy.isValid(image, ownerID: "student"))
    #expect(!ProfilePhotoPolicy.isValid(image, ownerID: "another"))
    var invalid = image
    invalid.secureURL = URL(string: "https://example.com/photo.jpg")!
    #expect(!ProfilePhotoPolicy.isValid(invalid, ownerID: "student"))
    invalid = image
    invalid.width = 513
    #expect(!ProfilePhotoPolicy.isValid(invalid, ownerID: "student"))
    invalid = image
    invalid.version = 0
    #expect(!ProfilePhotoPolicy.isValid(invalid, ownerID: "student"))
    #expect(!ProfilePhotoPolicy.isValid(image, ownerID: ""))
}
