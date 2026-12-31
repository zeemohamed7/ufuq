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
        let attachments = files.isEmpty ? [] : try await upload(files)
        do {
            try await createReport(id: id, studentID: studentID, value: value, category: category,
                                   urgency: urgency, attachments: attachments)
        } catch {
            // A previous attempt may have committed before the client lost its connection.
            guard let existing = try? await reports.document(id).getDocument(source: .server),
                  existing.get("studentID") as? String == studentID else { throw error }
        }
    }

    private func createReport(id: String, studentID: String, value: String,
                              category: ProjectBlocker.Category, urgency: ProjectBlocker.Urgency,
                              attachments: [UploadedAttachment]) async throws {
        let projectID = self.projectID
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            let db = Firestore.firestore()
            let projectRef = db.collection("projects").document(projectID)
            let reportRef = projectRef.collection("blockers").document(id)
            do {
                // Student reads require an existing report with a matching studentID.
                let projectSnap = try transaction.getDocument(projectRef)
                let timestamp = FieldValue.serverTimestamp()
                var data: [String: Any] = [
                    "id": id, "studentID": studentID, "text": value,
                    "category": category.rawValue, "urgency": urgency.rawValue,
                    "status": "open", "createdAt": timestamp
                ]
                if !attachments.isEmpty { data["evidence"] = attachments.map(\.firestoreData) }
                transaction.setData(data, forDocument: reportRef)
                Self.writeNotifications(
                    transaction: transaction, db: db, projectID: projectID, blockerID: id, event: .reported,
                    actorID: studentID, studentID: studentID,
                    supervisorIDs: projectSnap.get("supervisorIDs") as? [String] ?? [],
                    coordinatorIDs: [], cohortCoordinatorID: nil, isEscalated: false,
                    projectTitle: projectSnap.get("title") as? String ?? "", timestamp: timestamp
                )
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    func escalate(id: String, actorID: String, files: [CVFile]) async throws {
        let attachments = files.isEmpty ? [] : try await upload(files)
        let projectID = self.projectID
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            let db = Firestore.firestore()
            let projectRef = db.collection("projects").document(projectID)
            let reportRef = projectRef.collection("blockers").document(id)
            do {
                let reportSnap = try transaction.getDocument(reportRef)
                let projectSnap = try transaction.getDocument(projectRef)
                let coordinatorIDs = projectSnap.get("coordinatorIDs") as? [String] ?? []
                let cohortID = projectSnap.get("cohortID") as? String ?? ""
                let cohortCoordinatorID = try Self.resolveCohortCoordinatorID(
                    transaction: transaction, db: db, coordinatorIDs: coordinatorIDs, cohortID: cohortID
                )
                let timestamp = FieldValue.serverTimestamp()
                var update: [String: Any] = [
                    "escalated": true, "escalatedBy": actorID, "escalatedAt": timestamp
                ]
                if !attachments.isEmpty {
                    update["evidence"] = FieldValue.arrayUnion(attachments.map(\.firestoreData))
                }
                transaction.updateData(update, forDocument: reportRef)
                Self.writeNotifications(
                    transaction: transaction, db: db, projectID: projectID, blockerID: id, event: .escalated,
                    actorID: actorID, studentID: reportSnap.get("studentID") as? String ?? "",
                    supervisorIDs: [], coordinatorIDs: coordinatorIDs, cohortCoordinatorID: cohortCoordinatorID,
                    isEscalated: true, projectTitle: projectSnap.get("title") as? String ?? "", timestamp: timestamp
                )
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    private struct UploadedAttachment: Sendable {
        let id: String
        let name: String
        let byteCount: Int
        let encryptedURL: String
        let key: Data

        var firestoreData: [String: Any] {
            ["id": id, "name": name, "byteCount": byteCount, "encryptedURL": encryptedURL, "key": key]
        }
    }

    private func upload(_ files: [CVFile]) async throws -> [UploadedAttachment] {
        guard files.count <= ProjectBlocker.attachmentLimit else { throw CocoaError(.coderInvalidValue) }
        var attachments: [UploadedAttachment] = []
        for file in files {
            guard file.data.count <= EncryptedPDFStore.maximumSize else { throw CocoaError(.coderInvalidValue) }
            let id = UUID().uuidString
            let asset = try await EncryptedPDFStore.upload(file.data, id: id, folder: .blockerEvidence)
            attachments.append(UploadedAttachment(
                id: id, name: file.name, byteCount: file.data.count,
                encryptedURL: asset.url.absoluteString, key: asset.key
            ))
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
        let projectID = self.projectID

        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            let db = Firestore.firestore()
            let projectRef = db.collection("projects").document(projectID)
            let ref = projectRef.collection("blockers").document(reportID)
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
                let projectSnap = try transaction.getDocument(projectRef)
                let coordinatorIDs = projectSnap.get("coordinatorIDs") as? [String] ?? []
                let cohortID = projectSnap.get("cohortID") as? String ?? ""
                let cohortCoordinatorID = try Self.resolveCohortCoordinatorID(
                    transaction: transaction, db: db, coordinatorIDs: coordinatorIDs, cohortID: cohortID
                )
                let timestamp = FieldValue.serverTimestamp()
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
                Self.writeNotifications(
                    transaction: transaction, db: db, projectID: projectID, blockerID: reportID, event: .escalated,
                    actorID: supervisorID, studentID: studentID, supervisorIDs: [],
                    coordinatorIDs: coordinatorIDs, cohortCoordinatorID: cohortCoordinatorID,
                    isEscalated: true, projectTitle: projectSnap.get("title") as? String ?? "", timestamp: timestamp
                )
                return reportID
            } catch let error as NSError {
                errorPointer?.pointee = error
                return nil
            }
        }
    }

    func resolve(id: String, resolverID: String, note: String) async throws {
        let trimmedNote: String?
        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let value = ProjectBlocker.validatedText(note) else { throw CocoaError(.coderInvalidValue) }
            trimmedNote = value
        } else {
            trimmedNote = nil
        }
        let projectID = self.projectID
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            let db = Firestore.firestore()
            let projectRef = db.collection("projects").document(projectID)
            let reportRef = projectRef.collection("blockers").document(id)
            do {
                let reportSnap = try transaction.getDocument(reportRef)
                let projectSnap = try transaction.getDocument(projectRef)
                let timestamp = FieldValue.serverTimestamp()
                var update: [String: Any] = [
                    "status": "resolved", "resolvedBy": resolverID, "resolvedAt": timestamp
                ]
                if let trimmedNote {
                    update["resolutionNote"] = trimmedNote
                }
                transaction.updateData(update, forDocument: reportRef)
                Self.writeNotifications(
                    transaction: transaction, db: db, projectID: projectID, blockerID: id, event: .resolved,
                    actorID: resolverID, studentID: reportSnap.get("studentID") as? String ?? "",
                    supervisorIDs: projectSnap.get("supervisorIDs") as? [String] ?? [],
                    coordinatorIDs: [], cohortCoordinatorID: nil,
                    isEscalated: reportSnap.get("escalated") as? Bool == true,
                    projectTitle: projectSnap.get("title") as? String ?? "", timestamp: timestamp
                )
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    private nonisolated static func resolveCohortCoordinatorID(
        transaction: Transaction,
        db: Firestore,
        coordinatorIDs: [String],
        cohortID: String
    ) throws -> String? {
        guard coordinatorIDs.isEmpty, !cohortID.isEmpty else { return nil }
        let cohortSnap = try transaction.getDocument(db.collection("cohorts").document(cohortID))
        return cohortSnap.get("createdBy") as? String
    }

    private nonisolated static func writeNotifications(
        transaction: Transaction,
        db: Firestore,
        projectID: String,
        blockerID: String,
        event: BlockerNotificationEvent,
        actorID: String,
        studentID: String,
        supervisorIDs: [String],
        coordinatorIDs: [String],
        cohortCoordinatorID: String?,
        isEscalated: Bool,
        projectTitle: String,
        timestamp: FieldValue
    ) {
        let recipients = BlockerNotificationContent.recipientIDs(
            for: event, actorID: actorID, studentID: studentID, supervisorIDs: supervisorIDs,
            coordinatorIDs: coordinatorIDs, cohortCoordinatorID: cohortCoordinatorID, isEscalated: isEscalated
        )
        guard !recipients.isEmpty else { return }
        let notificationID = BlockerNotificationContent.notificationID(
            projectID: projectID, blockerID: blockerID, event: event
        )
        let title = BlockerNotificationContent.title(for: event)
        let message = BlockerNotificationContent.message(for: event, projectTitle: projectTitle)
        for recipientID in recipients {
            let ref = db.collection("users").document(recipientID)
                .collection("notifications").document(notificationID)
            transaction.setData([
                "id": notificationID,
                "recipientID": recipientID,
                "title": title,
                "message": message,
                "destination": NotificationDestination.blockerMessage.rawValue,
                "recordID": projectID,
                "blockerID": blockerID,
                "createdAt": timestamp,
                "readAt": NSNull()
            ], forDocument: ref)
        }
    }
}
