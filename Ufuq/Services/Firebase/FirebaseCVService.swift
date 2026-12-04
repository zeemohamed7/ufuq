import FirebaseAuth
import FirebaseCore
import FirebaseStorage
import Foundation
import UfuqModels

@MainActor
final class FirebaseCVService {
    func upload(_ file: CVFile, uid: String) async throws -> UfuqModels.DocumentReference {
        try requireSession(uid: uid)
        let id = UUID().uuidString
        let path = "cvs/\(uid)/\(id)"
        let metadata = StorageMetadata()
        metadata.contentType = "application/pdf"

        // A fresh object key preserves CVs already referenced by submitted applications.
        let uploaded = try await Storage.storage().reference(withPath: path)
            .putDataAsync(file.data, metadata: metadata)
        guard let timestamp = uploaded.timeCreated else {
            throw NSError(domain: "CVUpload", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "The uploaded file could not be verified. Your previous CV is still selected."])
        }
        return UfuqModels.DocumentReference(id: id, storagePath: path, fileName: file.name,
            contentType: "application/pdf", byteCount: file.data.count, uploadedBy: uid,
            uploadedAt: timestamp)
    }

    func download(_ document: UfuqModels.DocumentReference, uid: String) async throws -> CVFile {
        try requireSession(uid: uid)
        guard document.uploadedBy == uid, document.storagePath == "cvs/\(uid)/\(document.id)",
              document.contentType == "application/pdf" else {
            throw NSError(domain: "CVPreview", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "This CV reference is invalid. Upload your CV again."])
        }
        // Authenticated SDK reads keep private document access behind Storage rules.
        // No download-token URL or persistent phone-local copy is created.
        let data = try await Storage.storage().reference(withPath: document.storagePath)
            .data(maxSize: Int64(CVFile.maximumByteCount))
        try requireSession(uid: uid)
        return try await Task.detached(priority: .userInitiated) {
            try CVFile.validate(data: data, name: document.fileName)
        }.value
    }

    private func requireSession(uid: String) throws {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        // Storage's default initializer requires a configured bucket.
        guard let bucket = FirebaseApp.app()?.options.storageBucket, !bucket.isEmpty else {
            throw NSError(domain: "CVStorage", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "CV storage is not configured. Contact your coordinator."])
        }
        guard Auth.auth().currentUser?.uid == uid else {
            throw NSError(domain: "CVUpload", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Sign in again to access your CV."])
        }
    }
}
