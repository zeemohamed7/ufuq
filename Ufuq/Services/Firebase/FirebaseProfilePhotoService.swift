import FirebaseAuth
import FirebaseFirestore
import Foundation
import ImageIO
import UniformTypeIdentifiers
import UfuqModels

/// Public, unsigned profile-photo uploads. No API secret or Firebase token is sent to Cloudinary.
actor FirebaseProfilePhotoService {
    private func failure(_ message: String) -> NSError {
        NSError(domain: "ProfilePhoto", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    func remove(uid: String) async throws {
        guard Auth.auth().currentUser?.uid == uid else { throw failure("Sign in again before removing your photo.") }
        try await Firestore.firestore().collection("users").document(uid).updateData([
            "avatar": FieldValue.delete(), "updatedAt": FieldValue.serverTimestamp()
        ])
    }

    func uploadAndSave(_ source: Data, uid: String, role: UserRole) async throws -> CloudinaryImage {
        guard let preset = ProfilePhotoPolicy.uploadPreset(for: role) else {
            throw failure("Photo editing is unavailable for this workspace.")
        }
        let publicID = "avatars/\(uid)/\(UUID().uuidString)"
        guard Auth.auth().currentUser?.uid == uid else { throw failure("Sign in again before adding an image.") }
        guard !source.isEmpty, source.count <= 20 * 1024 * 1024,
              let imageSource = CGImageSourceCreateWithData(source as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 512
              ] as CFDictionary) else { throw failure("Choose an image smaller than 20 MB.") }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw failure("This photo could not be prepared. Choose another image.")
        }
        // Re-encoding the pixels omits original location/EXIF metadata.
        CGImageDestinationAddImage(destination, thumbnail, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= 3 * 1024 * 1024 else {
            throw failure("This photo is too large. Choose a smaller image.")
        }
        let boundary = "Ufuq-\(UUID().uuidString)"
        var body = Data()
        func append(_ string: String) { body.append(Data(string.utf8)) }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"upload_preset\"\r\n\r\n\(preset)\r\n")
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"public_id\"\r\n\r\n\(publicID)\r\n")
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"avatar.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        body.append(output as Data)
        append("\r\n--\(boundary)--\r\n")
        let url = URL(string: "https://api.cloudinary.com/v1_1/\(ProfilePhotoPolicy.cloudName)/image/upload")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.upload(for: request, from: body)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw failure("Photo upload failed. Check your connection and that the profile-photo preset is enabled.")
        }
        struct Upload: Decodable {
            let public_id: String
            let secure_url: URL
            let version: Int
            let width: Int
            let height: Int
        }
        let uploaded = try JSONDecoder().decode(Upload.self, from: data)
        let image = CloudinaryImage(publicID: uploaded.public_id, secureURL: uploaded.secure_url,
                                   version: uploaded.version, width: uploaded.width, height: uploaded.height)
        guard ProfilePhotoPolicy.isValid(image, ownerID: uid) else {
            throw failure("The photo preset returned an unsupported image. Check its public ID and JPEG settings.")
        }
        guard Auth.auth().currentUser?.uid == uid else { throw failure("Sign in again before saving your photo.") }
        try await Firestore.firestore().collection("users").document(uid).updateData([
            "avatar": try Firestore.Encoder().encode(image),
            "updatedAt": FieldValue.serverTimestamp()
        ])
        return image
    }
}
