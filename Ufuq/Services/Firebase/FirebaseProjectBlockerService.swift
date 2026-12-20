import Foundation
import FirebaseFirestore
import UfuqModels

@MainActor
struct FirebaseProjectBlockerService {
    let projectID: String

    private var reports: CollectionReference {
        Firestore.firestore().collection("projects").document(projectID).collection("blockers")
    }

    func load(studentID: String?) async throws -> [ProjectBlocker] {
        let query: Query = studentID.map { reports.whereField("studentID", isEqualTo: $0) } ?? reports
        let snapshot = try await query.getDocuments(source: .server)
        return try snapshot.documents.map { doc in
            let item = try doc.data(as: ProjectBlocker.self)
            guard item.id == doc.documentID else { throw CocoaError(.coderReadCorrupt) }
            return item
        }.sorted {
            if $0.status != $1.status { return $0.status == .open }
            return $0.createdAt > $1.createdAt
        }
    }

    func report(id: String, studentID: String, text: String) async throws {
        guard let value = ProjectBlocker.validatedText(text) else { throw CocoaError(.coderInvalidValue) }
        try await reports.document(id).setData([
            "id": id, "studentID": studentID, "text": value,
            "status": "open", "createdAt": FieldValue.serverTimestamp()
        ])
    }

    func resolve(id: String, supervisorID: String, note: String) async throws {
        var update: [String: Any] = [
            "status": "resolved", "resolvedBy": supervisorID, "resolvedAt": FieldValue.serverTimestamp()
        ]
        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let value = ProjectBlocker.validatedText(note) else { throw CocoaError(.coderInvalidValue) }
            update["resolutionNote"] = value
        }
        try await reports.document(id).updateData(update)
    }
}
