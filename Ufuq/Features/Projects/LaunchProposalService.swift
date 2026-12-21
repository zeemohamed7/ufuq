import CryptoKit
import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
enum LaunchProposalService {
    static let maximumSize = 7 * 1024 * 1024

    struct Reflection: Sendable {
        let launchID: String
        let completedWork: String
        let nextAction: String
        let individualContribution: String
    }

    static func submit(file: CVFile?, milestone: Milestone, reflection: Reflection? = nil,
                       prerequisiteID: String? = nil) async throws {
        guard (file?.data.count ?? 0) <= maximumSize else { throw Failure("Choose a PDF of 7 MiB or smaller.") }
        let db = Firestore.firestore()
        let milestoneRef = db.collection("milestones").document(milestone.id)
        let projectRef = db.collection("projects").document(milestone.projectID)
        let submission = db.collection("progressSubmissions").document()
        let pdf = db.collection("launchProposalPDFs").document(submission.documentID)
        let sid = submission.documentID
        let asset: CloudinaryAsset?
        if let file { asset = try await upload(file.data, id: sid) } else { asset = nil }
        let initialProject = try? await projectRef.getDocument(source: .server)
        let initialSupervisors = initialProject?.data()?["supervisorIDs"] as? [String] ?? []
        let notificationID = sid + "_submitted"
        var mutableNotificationRefs: [String: FirebaseFirestore.DocumentReference] = [:]
        for supervisorID in initialSupervisors where !supervisorID.isEmpty {
            mutableNotificationRefs[supervisorID] = db.collection("users").document(supervisorID)
                .collection("notifications").document(notificationID)
        }
        if !milestone.reviewerID.isEmpty {
            mutableNotificationRefs[milestone.reviewerID] = db.collection("users").document(milestone.reviewerID)
                .collection("notifications").document(notificationID)
        }
        let supervisorNotificationRefs = mutableNotificationRefs
        let timestamp = FieldValue.serverTimestamp()
        let selectedAt = Timestamp(date: Date())
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let snapshot = try transaction.getDocument(milestoneRef)
                let projectSnapshot = try transaction.getDocument(projectRef)
                let state = snapshot.data() ?? [:]
                let status = state["status"] as? String
                guard status == "inProgress" || status == "changesRequested" ||
                      ((reflection != nil || prerequisiteID != nil) && status == "upcoming") else {
                    throw Failure("This stage is no longer open for submission.")
                }
                let version = (state["currentVersion"] as? Int ?? 0) + 1
                var record: [String: Any] = [
                    "id": sid, "projectID": milestone.projectID, "milestoneID": milestone.id,
                    "studentID": milestone.studentID, "version": version,
                    "completedWork": reflection?.completedWork ?? "",
                    "nextAction": reflection?.nextAction ?? "",
                    "individualContribution": reflection?.individualContribution ?? "",
                    "images": [], "evidence": [], "createdAt": timestamp, "submittedAt": timestamp
                ]
                if let reflection { record["launchMilestoneID"] = reflection.launchID }
                if let prerequisiteID { record["prerequisiteMilestoneID"] = prerequisiteID }
                if let previous = state["currentSubmissionID"] as? String {
                    record["previousSubmissionID"] = previous
                }
                if let file, let asset {
                    record["evidence"] = [[
                        "id": sid, "storagePath": "launchProposalPDFs/" + sid, "fileName": file.name,
                        "contentType": "application/pdf", "byteCount": file.data.count,
                        "uploadedBy": milestone.studentID, "uploadedAt": selectedAt
                    ]]
                    transaction.setData(["encryptedURL": asset.url.absoluteString, "key": asset.key], forDocument: pdf)
                }
                transaction.setData(record, forDocument: submission)
                transaction.updateData(["status": "pendingReview", "currentSubmissionID": sid, "currentVersion": version],
                                       forDocument: milestoneRef)

                let projectData = projectSnapshot.data() ?? [:]
                let rawTitle = projectData["title"] as? String ?? ""
                let projectTitle = rawTitle.isEmpty ? "your project" : rawTitle
                let supervisorIDs = projectData["supervisorIDs"] as? [String] ?? []
                let reviewerID = state["reviewerID"] as? String ?? ""
                let rawRecipients = !reviewerID.isEmpty && supervisorIDs.contains(reviewerID) ? [reviewerID] : supervisorIDs
                var seenRecipients = Set<String>()
                let recipients = rawRecipients.filter { !$0.isEmpty && seenRecipients.insert($0).inserted }
                let stageLabel = Self.milestoneStageLabel(for: state["stage"] as? String ?? milestone.stage.rawValue)
                for recipientID in recipients {
                    guard let notificationRef = supervisorNotificationRefs[recipientID] else { continue }
                    transaction.setData([
                        "id": notificationID,
                        "recipientID": recipientID,
                        "title": "New submission to review",
                        "message": "A student submitted \(stageLabel) for \(projectTitle).",
                        "destination": "submission",
                        "recordID": milestone.id,
                        "createdAt": timestamp,
                        "readAt": NSNull()
                    ], forDocument: notificationRef)
                }
            } catch let failure {
                error?.pointee = failure as NSError
            }
            return nil
        }
    }

    static func current(milestoneID: String) async throws -> ProgressSubmission {
        let db = Firestore.firestore()
        let snapshot = try await db.collection("milestones").document(milestoneID).getDocument(source: .server)
        guard snapshot.data()?["status"] as? String == "pendingReview",
              let sid = snapshot.data()?["currentSubmissionID"] as? String else {
            throw Failure("There’s no current submission awaiting review.")
        }
        return try await db.collection("progressSubmissions").document(sid)
            .getDocument(source: .server).data(as: ProgressSubmission.self)
    }

    static func pdf(_ submission: ProgressSubmission) async throws -> Data {
        let snapshot = try await Firestore.firestore().collection("launchProposalPDFs")
            .document(submission.id).getDocument(source: .server)
        if let data = snapshot.data()?["data"] as? Data { return data }
        guard let values = snapshot.data(),
              let rawURL = values["encryptedURL"] as? String, let url = URL(string: rawURL),
              let key = values["key"] as? Data, key.count == 32,
              let file = submission.evidence.first, file.byteCount > 0, file.byteCount <= maximumSize,
              validAssetURL(url, id: submission.id) else {
            throw Failure("The proposal PDF is unavailable.")
        }
        let (stream, response) = try await URLSession.shared.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url else {
            throw Failure("Cloudinary could not deliver the proposal.")
        }
        let encryptedSize = file.byteCount + 28
        let expected = ((encryptedSize + 2) / 3) * 4 + 32
        var encrypted = Data(capacity: expected)
        for try await byte in stream {
            guard encrypted.count < expected else { throw Failure("The proposal file size did not match.") }
            encrypted.append(byte)
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: encrypted)
        guard envelope.ciphertext.count == encryptedSize else { throw Failure("The proposal download was incomplete.") }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: envelope.ciphertext), using: SymmetricKey(data: key))
    }

    private struct CloudinaryAsset: Sendable {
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

    private static func validAssetURL(_ url: URL, id: String) -> Bool {
        guard url.scheme == "https", url.host == "res.cloudinary.com", url.port == nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        let pattern = #"^/[A-Za-z0-9_-]+/raw/upload/v[0-9]+/launch-proposals/"# + id + #"\.json$"#
        return id.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil &&
            url.path.range(of: pattern, options: .regularExpression) != nil
    }

    private static func upload(_ data: Data, id: String) async throws -> CloudinaryAsset {
        let config = Bundle.main.url(forResource: "CVServiceConfig", withExtension: "plist")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? PropertyListDecoder().decode([String: String].self, from: $0) }
        guard let cloud = config?["CloudinaryCloudName"],
              cloud.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil,
              let endpoint = URL(string: "https://api.cloudinary.com/v1_1/\(cloud)/raw/upload") else {
            throw Failure("Configure the Cloudinary cloud name to submit proposals.")
        }
        let preset = config?["CloudinaryProposalUploadPreset"] ?? "ufuq_launch_unsigned"
        guard preset.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
            throw Failure("The Cloudinary proposal preset name is invalid.")
        }
        let key = SymmetricKey(size: .bits256)
        guard let encrypted = try AES.GCM.seal(data, using: key).combined else {
            throw Failure("The proposal could not be encrypted.")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let payload = try encoder.encode(Envelope(ciphertext: encrypted))
        let publicID = "launch-proposals/" + id + ".json"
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
              validAssetURL(asset.secure_url, id: id), asset.secure_url.path.hasPrefix("/" + cloud + "/") else {
            throw Failure("Cloudinary returned an unexpected proposal file.")
        }
        return CloudinaryAsset(url: asset.secure_url, key: key.withUnsafeBytes { Data($0) })
    }

    static func review(_ submission: ProgressSubmission, decision: ReviewDecision, feedback: String) async throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw Failure("Sign in to review this proposal.") }
        let note = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard note.count <= 5000, decision == .approved || !note.isEmpty else {
            throw Failure("Provide feedback of up to 5,000 characters when requesting a revision.")
        }
        let db = Firestore.firestore()
        let milestone = db.collection("milestones").document(submission.milestoneID)
        let project = db.collection("projects").document(submission.projectID)
        let review = db.collection("submissionReviews").document(submission.id)
        let notificationID = submission.id + "_reviewed"
        let notificationRef = db.collection("users").document(submission.studentID)
            .collection("notifications").document(notificationID)
        let timestamp = FieldValue.serverTimestamp()
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let snapshot = try transaction.getDocument(milestone)
                let projectSnapshot = try transaction.getDocument(project)
                let state = snapshot.data() ?? [:]
                guard state["status"] as? String == "pendingReview",
                      state["currentSubmissionID"] as? String == submission.id else {
                    throw Failure("This revision has already been reviewed or replaced.")
                }
                var update: [String: Any] = ["status": decision.rawValue]
                if decision == .approved { update["approvedAt"] = timestamp }
                transaction.updateData(update, forDocument: milestone)
                transaction.setData([
                    "id": submission.id, "submissionID": submission.id, "reviewerID": uid,
                    "decision": decision.rawValue, "feedback": note, "requestedChanges": [],
                    "verifiedSkills": [], "createdAt": timestamp
                ], forDocument: review)

                if let stateStudentID = state["studentID"] as? String, stateStudentID != submission.studentID {
                    throw Failure("This submission no longer matches its milestone student.")
                }
                let rawTitle = projectSnapshot.data()?["title"] as? String ?? ""
                let projectTitle = rawTitle.isEmpty ? "your project" : rawTitle
                let stageLabel = Self.milestoneStageLabel(for: state["stage"] as? String ?? "")
                let title = decision == .approved ? "Milestone approved" : "Revision requested"
                let message = decision == .approved
                    ? "Your \(stageLabel) submission for \(projectTitle) was approved."
                    : "Your supervisor requested changes on \(stageLabel) for \(projectTitle)."
                transaction.setData([
                    "id": notificationID,
                    "recipientID": submission.studentID,
                    "title": title,
                    "message": message,
                    "destination": "submission",
                    "recordID": submission.milestoneID,
                    "createdAt": timestamp,
                    "readAt": NSNull()
                ], forDocument: notificationRef)
            } catch let failure {
                error?.pointee = failure as NSError
            }
            return nil
        }
    }

    private nonisolated static func milestoneStageLabel(for rawStage: String) -> String {
        switch rawStage {
        case JourneyStage.launch.rawValue: "Project Proposal"
        case JourneyStage.orbit.rawValue: "Biweekly Reflection 1"
        case JourneyStage.firstContact.rawValue: "Biweekly Reflection 2"
        case JourneyStage.checkpoint.rawValue: "Biweekly Reflection 3"
        case JourneyStage.alignment.rawValue: "Biweekly Reflection 4"
        case JourneyStage.finalOrbit.rawValue: "Thesis & ES Reflection"
        case JourneyStage.landing.rawValue: "Demo · Viva Voce"
        default: "milestone"
        }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
