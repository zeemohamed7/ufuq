import FirebaseAuth
import Foundation
import ImageIO
import UniformTypeIdentifiers
import UfuqModels

/// Public, unsigned cover uploads. No API secret or Firebase token is sent to Cloudinary.
actor OpportunityImageUploader {
    private func failure(_ message: String) -> NSError {
        NSError(domain: "OpportunityImage", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    func upload(_ source: Data, uid: String) async throws -> CloudinaryImage {
        guard Auth.auth().currentUser?.uid == uid else { throw failure("Sign in again before adding an image.") }
        guard !source.isEmpty, source.count <= 20 * 1024 * 1024,
              let imageSource = CGImageSourceCreateWithData(source as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600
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
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"upload_preset\"\r\n\r\n\(OpportunityCoverPolicy.uploadPreset)\r\n")
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"cover.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        body.append(output as Data)
        append("\r\n--\(boundary)--\r\n")
        let url = URL(string: "https://api.cloudinary.com/v1_1/\(OpportunityCoverPolicy.cloudName)/image/upload")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.upload(for: request, from: body)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw failure("Image upload failed. Check your connection and that the opportunity cover upload preset is enabled.")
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
        guard OpportunityCoverPolicy.isValid(image) else {
            throw failure("The image upload preset returned an unsupported image. Check its folder and JPEG settings.")
        }
        return image
    }
}
