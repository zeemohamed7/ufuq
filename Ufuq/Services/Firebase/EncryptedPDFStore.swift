import CryptoKit
import Foundation

enum EncryptedPDFStore {
    enum Folder: String {
        case blockerEvidence = "blocker-evidence"
        case proposals = "launch-proposals"
        case projectFiles = "project-files"
    }

    static let maximumSize = 7 * 1024 * 1024

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func download(url: URL, id: String, folder: Folder, key: Data, byteCount: Int) async throws -> Data {
        guard key.count == 32, (1...maximumSize).contains(byteCount), validAssetURL(url, id: id, folder: folder)
        else { throw Failure("The PDF is unavailable.") }
        let source = DemoAsset.source(for: url)
        let (stream, response) = try await URLSession.shared.bytes(from: source)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == source else {
            throw Failure("Cloudinary could not deliver the PDF.")
        }
        let encryptedSize = byteCount + 28
        let expected = ((encryptedSize + 2) / 3) * 4 + 32
        var encrypted = Data(capacity: expected)
        for try await byte in stream {
            guard encrypted.count < expected else { throw Failure("The PDF file size did not match.") }
            encrypted.append(byte)
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: encrypted)
        guard envelope.ciphertext.count == encryptedSize else { throw Failure("The PDF download was incomplete.") }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: envelope.ciphertext), using: SymmetricKey(data: key))
    }

    struct CloudinaryAsset: Sendable {
        let url: URL
        let key: Data
    }

    private struct Envelope: Codable {
        let ciphertext: Data
    }

    private struct UploadResponse: Decodable {
        let secure_url: URL
        let public_id: String
        let bytes: Int
    }

    private static func validAssetURL(_ url: URL, id: String, folder: Folder) -> Bool {
        guard url.scheme == "https", url.host == "res.cloudinary.com", url.port == nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        let pattern = #"^/[A-Za-z0-9_-]+/raw/upload/v[0-9]+/"# + folder.rawValue + "/" + id + #"\.json$"#
        return id.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil &&
            url.path.range(of: pattern, options: .regularExpression) != nil
    }

    static func upload(_ data: Data, id: String, folder: Folder) async throws -> CloudinaryAsset {
        let config = Bundle.main.url(forResource: "CVServiceConfig", withExtension: "plist")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? PropertyListDecoder().decode([String: String].self, from: $0) }
        guard let cloud = config?["CloudinaryCloudName"],
              cloud.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil,
              let endpoint = URL(string: "https://api.cloudinary.com/v1_1/\(cloud)/raw/upload") else {
            throw Failure("Configure the Cloudinary cloud name to upload PDFs.")
        }
        let preset = config?["CloudinaryProposalUploadPreset"] ?? "ufuq_launch_unsigned"
        guard preset.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
            throw Failure("The Cloudinary proposal preset name is invalid.")
        }
        let key = SymmetricKey(size: .bits256)
        guard let encrypted = try AES.GCM.seal(data, using: key).combined else {
            throw Failure("The PDF could not be encrypted.")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let payload = try encoder.encode(Envelope(ciphertext: encrypted))
        let publicID = folder.rawValue + "/" + id + ".json"
        let boundary = UUID().uuidString
        var body = Data()
        for (field, value) in [("upload_preset", preset), ("public_id", publicID)] {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(id).json\"\r\nContent-Type: application/json\r\n\r\n".utf8))
        body.append(payload)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 120
        let (response, status) = try await URLSession.shared.data(for: request)
        guard let http = status as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Failure("Cloudinary rejected the upload. Check that the proposal upload preset is enabled for JSON files.")
        }
        let asset = try JSONDecoder().decode(UploadResponse.self, from: response)
        guard asset.public_id == publicID, asset.bytes == payload.count,
              validAssetURL(asset.secure_url, id: id, folder: folder), asset.secure_url.path.hasPrefix("/" + cloud + "/") else {
            throw Failure("Cloudinary returned an unexpected PDF file.")
        }
        return CloudinaryAsset(url: asset.secure_url, key: key.withUnsafeBytes { Data($0) })
    }
}
