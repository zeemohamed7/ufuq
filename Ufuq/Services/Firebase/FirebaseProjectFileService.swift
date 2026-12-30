import FirebaseFirestore
import Foundation
import PDFKit
import UfuqModels

@MainActor
struct FirebaseProjectFileService {
    let projectID: String
    private var project: FirebaseFirestore.DocumentReference {
        Firestore.firestore().collection("projects").document(projectID)
    }
    private var files: CollectionReference { project.collection("files") }

    struct Page {
        let files: [ProjectFile]
        let next: DocumentSnapshot?
    }

    func list(after cursor: DocumentSnapshot? = nil, limit: Int = 10) async throws -> Page {
        var query = files.order(by: "uploadedAt", descending: true).limit(to: limit + 1)
        if let cursor { query = query.start(afterDocument: cursor) }
        let records = try await query.getDocuments(source: .server).documents
        return try Self.page(records, limit: limit)
    }

    /// Observe the loaded window so inserts and deletions cannot leave gaps between pages.
    func listen(limit: Int, onChange: @escaping (Result<Page, Error>) -> Void) -> ListenerRegistration {
        files.order(by: "uploadedAt", descending: true).limit(to: limit + 1)
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                if let error { onChange(.failure(error)); return }
                guard let snapshot, !snapshot.metadata.isFromCache,
                      !snapshot.metadata.hasPendingWrites else { return }
                do { onChange(.success(try Self.page(snapshot.documents, limit: limit))) }
                catch { onChange(.failure(error)) }
            }
    }

    private nonisolated static func page(_ records: [QueryDocumentSnapshot], limit: Int) throws -> Page {
        let visible = records.prefix(limit)
        let items = try visible.map { doc in
            let data = doc.data()
            guard let name = data["fileName"] as? String, ProjectFile.validName(name),
                  let size = data["byteCount"] as? Int, let uid = data["uploadedBy"] as? String,
                  let author = data["uploaderName"] as? String, let date = data["uploadedAt"] as? Timestamp else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return ProjectFile(id: doc.documentID, fileName: name, byteCount: size, uploadedBy: uid,
                               uploaderName: author, uploadedAt: date.dateValue())
        }
        return Page(files: items, next: records.count > limit ? visible.last : nil)
    }

    func upload(url: URL, account: UserAccount, role: UserRole) async throws {
        let file: CVFile
        do { file = try await CVFile.read(at: url) }
        catch CVFile.ValidationError.tooLarge { throw EncryptedPDFStore.Failure("Choose a PDF up to 7 MiB.") }
        guard file.data.count <= EncryptedPDFStore.maximumSize else {
            throw EncryptedPDFStore.Failure("Choose a PDF up to 7 MiB.")
        }
        guard let pdf = PDFDocument(data: file.data), !pdf.isLocked else {
            throw EncryptedPDFStore.Failure("Choose a PDF that opens without a password.")
        }
        guard ProjectFile.validName(file.name) else {
            throw EncryptedPDFStore.Failure("Choose a file with a .pdf extension and a name up to 255 characters.")
        }
        let current = try await FirebaseProjectMessagingService().project(id: projectID)
        guard current.canUploadFiles(uid: account.id, role: role) else {
            throw EncryptedPDFStore.Failure("Only current team members can upload files to an active project.")
        }
        let ref = files.document()
        let asset = try await EncryptedPDFStore.upload(file.data, id: ref.documentID, folder: .projectFiles)
        try await ref.setData([
            "fileName": file.name, "byteCount": file.data.count, "contentType": "application/pdf",
            "uploadedBy": account.id, "uploaderName": account.displayName, "uploadedAt": FieldValue.serverTimestamp(),
            "encryptedURL": asset.url.absoluteString, "key": asset.key
        ])
    }

    func download(_ file: ProjectFile) async throws -> Data {
        let snapshot = try await files.document(file.id).getDocument(source: .server)
        guard let urlString = snapshot.get("encryptedURL") as? String, let url = URL(string: urlString),
              let key = snapshot.get("key") as? Data else { throw FirebaseProjectService.ReadError.invalidRecord }
        return try await EncryptedPDFStore.download(url: url, id: file.id, folder: .projectFiles,
                                                    key: key, byteCount: file.byteCount)
    }

    func delete(_ file: ProjectFile) async throws {
        try await files.document(file.id).delete()
    }
}
