import Foundation
import FirebaseFirestore
import UfuqModels

@MainActor
struct FirebaseProjectBlockerService {
    let projectID: String

    private var reports: CollectionReference {
        Firestore.firestore().collection("projects").document(projectID).collection("blockers")
    }

    func load(studentID: String?, escalatedOnly: Bool = false) async throws -> [ProjectBlocker] {
        var query: Query = reports
        if let studentID { query = query.whereField("studentID", isEqualTo: studentID) }
        if escalatedOnly { query = query.whereField("escalated", isEqualTo: true) }
        let snapshot = try await query.getDocuments(source: .server)
        return try snapshot.documents.map { doc in
            let item = try doc.data(as: ProjectBlocker.self)
            guard item.id == doc.documentID else { throw CocoaError(.coderReadCorrupt) }
            return item
        }.sorted { ProjectBlocker.prioritizes($0, over: $1) }
    }

    func coordinatorNames(project: Project, reports: [ProjectBlocker], directoryNames: [String: String]) async throws -> [String: String] {
        guard project.id == projectID else { throw FirebaseProjectService.ReadError.invalidRecord }
        var names = directoryNames.filter {
            !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.contains("@")
        }
        let directory = FirebaseProjectMessagingService()
        for id in Set(reports.map(\.studentID)) where names[id] == nil && project.studentIDs.contains(id) {
            if let name = try await directory.studentDisplayName(projectID: projectID, studentID: id) {
                names[id] = name
            }
        }
        return names
    }

    func report(id: String, studentID: String, text: String,
                category: ProjectBlocker.Category, urgency: ProjectBlocker.Urgency, files: [CVFile]) async throws {
        guard let value = ProjectBlocker.validatedText(text) else { throw CocoaError(.coderInvalidValue) }
        var data: [String: Any] = [
            "id": id, "studentID": studentID, "text": value,
            "category": category.rawValue, "urgency": urgency.rawValue,
            "status": "open", "createdAt": FieldValue.serverTimestamp()
        ]
        if !files.isEmpty { data["evidence"] = try await upload(files) }
        try await reports.document(id).setData(data)
    }

    func escalate(id: String, actorID: String, files: [CVFile]) async throws {
        var update: [String: Any] = [
            "escalated": true, "escalatedBy": actorID, "escalatedAt": FieldValue.serverTimestamp()
        ]
        if !files.isEmpty { update["evidence"] = FieldValue.arrayUnion(try await upload(files)) }
        try await reports.document(id).updateData(update)
    }

    private func upload(_ files: [CVFile]) async throws -> [[String: Any]] {
        guard files.count <= ProjectBlocker.attachmentLimit else { throw CocoaError(.coderInvalidValue) }
        var attachments: [[String: Any]] = []
        for file in files {
            guard file.data.count <= EncryptedPDFStore.maximumSize else { throw CocoaError(.coderInvalidValue) }
            let id = UUID().uuidString
            let asset = try await EncryptedPDFStore.upload(file.data, id: id, folder: .blockerEvidence)
            attachments.append(["id": id, "name": file.name, "byteCount": file.data.count,
                                "encryptedURL": asset.url.absoluteString, "key": asset.key])
        }
        return attachments
    }

    func download(reportID: String, attachmentID: String) async throws -> Data {
        let snapshot = try await reports.document(reportID).getDocument(source: .server)
        let report = try snapshot.data(as: ProjectBlocker.self)
        guard let file = report.evidence?.first(where: { $0.id == attachmentID }),
              let url = URL(string: file.encryptedURL) else { throw CocoaError(.fileNoSuchFile) }
        return try await EncryptedPDFStore.download(url: url, id: file.id, folder: .blockerEvidence,
                                                    key: file.key, byteCount: file.byteCount)
    }

    func escalateConcern(
        studentID: String,
        supervisorID: String,
        milestoneID: String?,
        text: String,
        category: ProjectBlocker.Category,
        urgency: ProjectBlocker.Urgency
    ) async throws {
        guard let value = ProjectBlocker.validatedText(text) else {
            throw CocoaError(.coderInvalidValue)
        }
        let cleanedMilestone = milestoneID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveMilestoneID = (cleanedMilestone?.isEmpty == false) ? cleanedMilestone : nil
        let reportID = effectiveMilestoneID.map { "sup_\($0)" } ?? "sup_\(studentID)"
        let ref = reports.document(reportID)
        let timestamp = FieldValue.serverTimestamp()

        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let existing = try transaction.getDocument(ref)
                if existing.exists {
                    let message = effectiveMilestoneID != nil
                        ? "An escalation has already been submitted for this milestone."
                        : "An escalation has already been submitted for this student."
                    errorPointer?.pointee = NSError(
                        domain: "FirebaseProjectBlockerService",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: message]
                    )
                    return nil
                }
                var fields: [String: Any] = [
                    "id": reportID,
                    "studentID": studentID,
                    "reportedBy": supervisorID,
                    "text": value,
                    "category": category.rawValue,
                    "urgency": urgency.rawValue,
                    "status": "open",
                    "createdAt": timestamp,
                    "escalated": true,
                    "escalatedAt": timestamp,
                    "escalatedBy": supervisorID
                ]
                if let effectiveMilestoneID {
                    fields["milestoneID"] = effectiveMilestoneID
                }
                transaction.setData(fields, forDocument: ref)
                return reportID
            } catch let error as NSError {
                errorPointer?.pointee = error
                return nil
            }
        }
    }

    func resolve(id: String, resolverID: String, note: String) async throws {
        var update: [String: Any] = [
            "status": "resolved", "resolvedBy": resolverID, "resolvedAt": FieldValue.serverTimestamp()
        ]
        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let value = ProjectBlocker.validatedText(note) else { throw CocoaError(.coderInvalidValue) }
            update["resolutionNote"] = value
        }
        try await reports.document(id).updateData(update)
    }
}
