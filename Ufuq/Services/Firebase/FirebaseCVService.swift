import FirebaseAuth
import FirebaseCore
import Foundation
import UfuqModels

/// Firebase authenticates requests; the backend resolves private Cloudinary assets.
/// DocumentReference keeps its existing logical cvs/{uid}/{id} path and schema.
@MainActor
final class FirebaseCVService {
    func upload(_ file: CVFile, uid: String) async throws -> UfuqModels.DocumentReference {
        var request = try await authorizedRequest(uid: uid)
        request.httpMethod = "POST"
        request.setValue("application/pdf", forHTTPHeaderField: "Content-Type")
        let filename = file.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        request.setValue(filename, forHTTPHeaderField: "X-CV-Filename")
        request.httpBody = file.data
        let data = try await perform(request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let date = formatter.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: try decoder.singleValueContainer(),
                    debugDescription: "Invalid CV upload timestamp.")
            }
            return date
        }
        let uploaded = try decoder.decode(UfuqModels.DocumentReference.self, from: data)
        try validate(uploaded, uid: uid)
        guard uploaded.fileName == file.name, uploaded.byteCount == file.data.count else {
            throw failure("The uploaded CV metadata could not be verified.")
        }
        return uploaded
    }

    func download(_ document: UfuqModels.DocumentReference, uid: String) async throws -> CVFile {
        try validate(document, uid: uid)
        var request = try await authorizedRequest(uid: uid, id: document.id)
        request.httpMethod = "GET"
        let data = try await perform(request)
        return try await Task.detached(priority: .userInitiated) {
            try CVFile.validate(data: data, name: document.fileName)
        }.value
    }

    private func validate(_ document: UfuqModels.DocumentReference, uid: String) throws {
        guard document.uploadedBy == uid,
              document.id.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil,
              document.storagePath == "cvs/\(uid)/\(document.id)",
              document.contentType == "application/pdf",
              document.byteCount > 0, document.byteCount <= CVFile.maximumByteCount else {
            throw failure("This CV reference is invalid. Upload your CV again.")
        }
    }

    private func authorizedRequest(uid: String, id: String? = nil) async throws -> URLRequest {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard let user = Auth.auth().currentUser, user.uid == uid else {
            throw failure("Sign in again to access your CV.")
        }
        // Local bundle configuration selects the host without changing the CV contract.
        // Require HTTPS before attaching a Firebase ID token to any request.
        guard let path = Bundle.main.path(forResource: "CVServiceConfig", ofType: "plist"),
              let configuration = NSDictionary(contentsOfFile: path),
              let endpoint = configuration["CVServiceURL"] as? String,
              var components = URLComponents(string: endpoint),
              components.scheme == "https", let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              !endpoint.contains("YOUR-SERVICE") else {
            throw failure("The private CV backend is not configured. Add the deployed HTTPS endpoint to CVServiceConfig.plist.")
        }
        if let id { components.queryItems = [URLQueryItem(name: "id", value: id)] }
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 120
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let token = try await user.getIDToken()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        // Ephemeral sessions avoid persisting private PDF responses on disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw failure("The CV service returned an invalid response.")
        }
        guard (200..<300).contains(response.statusCode) else {
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: String]
            throw failure(json?["error"] ?? (response.statusCode == 404
                ? "The configured private CV endpoint was not found."
                : "The CV service failed (HTTP \(response.statusCode))."))
        }
        guard data.count <= CVFile.maximumByteCount else { throw CVFile.ValidationError.tooLarge }
        return data
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "CVService", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
