import FirebaseAuth
import FirebaseCore
import FirebaseStorage
import Foundation
import UfuqModels

/// Direct unsigned Cloudinary PDF upload. Firestore metadata is saved separately
/// after acknowledgement; a downloadURL is accessible to anyone holding the link.
@MainActor
final class FirebaseCVService {
    private struct Configuration {
        let cloudName: String
        let preset: String
    }
    private struct UploadResponse: Decodable {
        let publicID: String
        let secureURL: URL
        let bytes: Int
        let resourceType: String
        let type: String
        let createdAt: String
        enum CodingKeys: String, CodingKey {
            case publicID = "public_id", secureURL = "secure_url", bytes
            case resourceType = "resource_type", type, createdAt = "created_at"
        }
    }

    func upload(_ file: CVFile, uid: String) async throws -> UfuqModels.DocumentReference {
        try requireSession(uid)
        let config = try configuration()
        let id = UUID().uuidString
        let path = "cvs/\(uid)/\(id)"
        let boundary = UUID().uuidString
        var body = Data()
        for (name, value) in [("upload_preset", config.preset), ("public_id", path + ".pdf")] {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        // A generated transport filename avoids placing unescaped user input in multipart headers.
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(id).pdf\"\r\nContent-Type: application/pdf\r\n\r\n".utf8))
        body.append(file.data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: URL(string: "https://api.cloudinary.com/v1_1/\(config.cloudName)/raw/upload")!)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 120
        // Unsigned upload requires no API secret. Never send Firebase tokens to Cloudinary.
        let data = try await perform(request)
        let response = try JSONDecoder().decode(UploadResponse.self, from: data)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fractionalDate = formatter.date(from: response.createdAt)
        formatter.formatOptions = [.withInternetDateTime]
        guard response.publicID == path + ".pdf", response.resourceType == "raw",
              response.type == "upload", response.bytes == file.data.count,
              let timestamp = fractionalDate ?? formatter.date(from: response.createdAt) else {
            throw failure("The PDF upload response does not match this CV. Check the preset's public ID settings.")
        }
        let reference = UfuqModels.DocumentReference(id: id, storagePath: path,
            fileName: file.name, contentType: "application/pdf", byteCount: response.bytes,
            uploadedBy: uid, uploadedAt: timestamp, downloadURL: response.secureURL)
        guard reference.isValidCloudinaryCV(cloudName: config.cloudName) else {
            throw failure("Cloudinary returned an invalid PDF link.")
        }
        try requireSession(uid)
        return reference
    }

    func download(_ document: UfuqModels.DocumentReference, uid: String) async throws -> CVFile {
        try requireSession(uid)
        guard document.storagePath == "cvs/\(document.uploadedBy)/\(document.id)",
              document.contentType == "application/pdf",
              document.byteCount > 0, document.byteCount <= CVFile.maximumByteCount else {
            throw failure("This CV reference is invalid. Upload your CV again.")
        }
        let data: Data
        if let url = document.downloadURL {
            let config = try configuration()
            guard document.isValidCloudinaryCV(cloudName: config.cloudName) else {
                throw failure("This Cloudinary CV link is invalid.")
            }
            data = try await perform(URLRequest(url: DemoAsset.source(for: url)))
        } else {
            // Public submitted links may be previewed by their authenticated recipient.
            // Legacy private objects still require owner access.
            guard document.uploadedBy == uid else {
                throw failure("This older private CV is only available to its owner. Ask the applicant to upload a current CV.")
            }
            data = try await Storage.storage().reference(withPath: document.storagePath)
                .data(maxSize: Int64(CVFile.maximumByteCount))
        }
        return try await Task.detached(priority: .userInitiated) {
            try CVFile.validate(data: data, name: document.fileName)
        }.value
    }

    private func requireSession(_ uid: String) throws {
        guard FirebaseBootstrap.status == .ready else { throw FirebaseAccountService.ServiceError.notConfigured }
        guard Auth.auth().currentUser?.uid == uid else { throw failure("Sign in again to access your CV.") }
    }

    private func configuration() throws -> Configuration {
        guard let path = Bundle.main.path(forResource: "CVServiceConfig", ofType: "plist"),
              let values = NSDictionary(contentsOfFile: path),
              let cloud = values["CloudinaryCloudName"] as? String,
              cloud.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
              let preset = values["CloudinaryUploadPreset"] as? String, !preset.isEmpty,
              preset.rangeOfCharacter(from: .newlines) == nil else {
            throw failure("Configure the Cloudinary cloud name and unsigned PDF preset in CVServiceConfig.plist.")
        }
        return Configuration(cloudName: cloud, preset: preset)
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw failure("Invalid CV service response.") }
        guard (200..<300).contains(response.statusCode) else {
            if request.httpMethod != "POST",
               response.url?.host == "res.cloudinary.com",
               [401, 403].contains(response.statusCode),
               response.value(forHTTPHeaderField: "X-Cld-Error")?.localizedCaseInsensitiveContains("ACL") == true {
                throw failure("Cloudinary blocked PDF delivery. In Cloudinary Settings → Security, enable Allow delivery of PDF and ZIP files, then retry. An earlier blocked response may remain cached briefly.")
            }
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let details = (json?["error"] as? [String: Any])?["message"] as? String
            throw failure(details ?? "CV request failed (HTTP \(response.statusCode)). Check that PDF delivery is enabled in Cloudinary.")
        }
        guard data.count <= CVFile.maximumByteCount else { throw CVFile.ValidationError.tooLarge }
        return data
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "CVService", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
