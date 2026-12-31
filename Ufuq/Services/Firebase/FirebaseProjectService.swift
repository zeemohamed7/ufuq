import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebaseProjectService {
    enum ReadError: LocalizedError {
        case invalidRecord
        case assignmentUnavailable
        case assignmentConflict
        var errorDescription: String? {
            switch self {
            case .invalidRecord:
                "A project record is invalid. Contact your coordinator."
            case .assignmentUnavailable:
                "Only an active academic supervisor assigned to this cohort can be added."
            case .assignmentConflict:
                "The project or supervisor assignment changed. Refresh and try again."
            }
        }
    }

    func projects(uid: String, role: UserRole) async throws -> [Project] {
        guard FirebaseBootstrap.status == .ready else { throw FirebaseAccountService.ServiceError.notConfigured }
        let db = Firestore.firestore()
        let base = db.collection("projects")
        var queries: [Query] = []
        switch role {
        case .student, .supervisor:
            let student = role == .student
            let member = student ? "studentID" : "supervisorID"
            let records = try await db.collection(student ? "studentEnrollments" : "supervisorParticipations")
                .whereField(member, isEqualTo: uid).getDocuments(source: .server)
            for record in records.documents {
                guard record.get("status") as? String == "active",
                      let cohort = record.get("cohortID") as? String,
                      record.documentID == "\(uid)_\(cohort)" else { continue }
                queries.append(base.whereField(member + "s", arrayContains: uid)
                    .whereField("cohortID", isEqualTo: cohort))
            }
        case .industryPartner:
            queries = [base.whereField("industryPartnerIDs", arrayContains: uid)]
        case .coordinator:
            let scope = try await FirebaseAcademicAccessService().catalogue(includeInactiveCohorts: true)
            queries = scope.cohorts.map { base.whereField("cohortID", isEqualTo: $0.id) }
        }
        var documents: [QueryDocumentSnapshot] = []
        for query in queries {
            let result = try await query.getDocuments(source: .server)
            documents.append(contentsOf: result.documents)
        }
        let projects = try documents.map { document in
            let project = try document.data(as: Project.self)
            guard project.id == document.documentID else { throw ReadError.invalidRecord }
            return project
        }.sorted { $0.createdAt > $1.createdAt }
        if role == .coordinator { return try await resolvingSupervisorNames(projects) }
        return projects
    }

    // Older app builds used JSONEncoder's seconds since 1 January 2001.
    static func decodeStructure<T: Decodable>(_ type: T.Type, data: [String: Any]) throws -> T {
        var fields = data
        if let seconds = fields["semesterStartDate"] as? Double {
            fields["semesterStartDate"] = Timestamp(date: Date(timeIntervalSinceReferenceDate: seconds))
        }
        if var stages = fields["stages"] as? [[String: Any]] {
            for i in stages.indices {
                if let seconds = stages[i]["dueDate"] as? Double {
                    stages[i]["dueDate"] = Timestamp(date: Date(timeIntervalSinceReferenceDate: seconds))
                }
            }
            fields["stages"] = stages
        }
        return try Firestore.Decoder().decode(type, from: fields)
    }

    func partnerDecisions(for records: [Milestone]) async throws -> [PartnerProjectDecision] {
        let ids = records.filter {
            $0.status == .approved && ($0.stage == .launch || $0.stage == .landing)
        }.compactMap(\.currentSubmissionID)
        var decisions: [PartnerProjectDecision] = []
        try await concurrentReads(ids) { id in
            try await PartnerProjectApprovalService.decision(submissionID: id)
        } consume: { receipt in
            if let receipt { decisions.append(receipt) }
        }
        return decisions
    }

    func journey(project: Project, uid: String, role: UserRole, studentID: String? = nil) async throws -> JourneyTimeline {
        let all = try await milestones(projectID: project.id, uid: uid, role: role)
        let staffJourney = role == .supervisor || role == .coordinator
        let records = role != .student && studentID != nil ? all.filter { $0.studentID == studentID } : all
        var decisions: [PartnerProjectDecision] = []
        if role == .student || (staffJourney && Set(records.map(\.studentID)).count == 1) {
            decisions = try await partnerDecisions(for: records)
        }
        guard role == .student || (staffJourney && Set(records.map(\.studentID)).count <= 1), !project.journeyTemplateID.isEmpty,
              !project.journeyTemplateID.contains("/") else { return JourneyTimeline(milestones: records, partnerDecisions: decisions) }

        // Always read the project's immutable version, never the newest cohort template.
        do {
            let document = try await Firestore.firestore().collection("journeyTemplates")
                .document(project.journeyTemplateID).getDocument(source: .server)
            guard let data = document.data() else { throw ReadError.invalidRecord }
            let template = try Self.decodeStructure(JourneyTemplate.self, data: data)
            guard template.isPublishedVersion(for: project) else { throw ReadError.invalidRecord }
            return JourneyTimeline(milestones: records, template: template, partnerDecisions: decisions)
        } catch {
            try Task.checkCancellation()
            guard !records.isEmpty else { throw error }
            return JourneyTimeline(milestones: records, templateUnavailable: true, partnerDecisions: decisions)
        }
    }

    func milestones(projectID: String, uid: String, role: UserRole) async throws -> [Milestone] {
        var query: Query = Firestore.firestore().collection("milestones").whereField("projectID", isEqualTo: projectID)
        if role == .student { query = query.whereField("studentID", isEqualTo: uid) }
        let result = try await query.getDocuments(source: .server)
        return try result.documents.map { document in
            let milestone = try document.data(as: Milestone.self)
            guard milestone.id == document.documentID, milestone.projectID == projectID else { throw ReadError.invalidRecord }
            return milestone
        }.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
    }

    func projects(cohortID: String) async throws -> [Project] {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        let result = try await Firestore.firestore().collection("projects")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)
        let projects = try result.documents.map { document in
            let project = try document.data(as: Project.self)
            guard project.id == document.documentID, project.cohortID == cohortID else {
                throw ReadError.invalidRecord
            }
            return project
        }.sorted { $0.createdAt > $1.createdAt }
        return try await resolvingSupervisorNames(projects)
    }

    /// Fill missing display names once per cohort, without changing project assignments or stored records.
    private func resolvingSupervisorNames(_ projects: [Project]) async throws -> [Project] {
        let cohorts = Set(projects.filter { project in
            project.supervisorIDs.contains { project.supervisorDisplayName(for: $0) == nil }
        }.map(\.cohortID))
        guard !cohorts.isEmpty else { return projects }
        var names: [String: String] = [:]
        for cohortID in cohorts.sorted() {
            let entries = try await FirebaseAcademicAccessService().academicDirectory(cohortID: cohortID, role: .supervisor)
            for entry in entries {
                let name = entry.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { names[entry.id] = name }
            }
        }
        return projects.map { original in
            var project = original
            var resolved = project.supervisorNames ?? [:]
            for id in project.supervisorIDs where project.supervisorDisplayName(for: id) == nil {
                if let name = names[id] { resolved[id] = name }
            }
            project.supervisorNames = resolved
            return project
        }
    }

    func setSupervisor(_ supervisorID: String, assigned: Bool, to projectID: String) async throws {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard let coordinatorID = Auth.auth().currentUser?.uid,
              projectID.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil,
              supervisorID.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let db = Firestore.firestore()
        let projectRef = db.collection("projects").document(projectID)
        let initialProject = try await projectRef.getDocument(source: .server)
        guard initialProject.exists,
              let cohortID = initialProject.data()?["cohortID"] as? String else {
            throw ReadError.invalidRecord
        }
        let cohortRef = db.collection("cohorts").document(cohortID)
        let accountRef = db.collection("academicDirectory").document(cohortID).collection("accounts").document(supervisorID)
        let participationRef = db.collection("supervisorParticipations")
            .document("\(supervisorID)_\(cohortID)")
        let operationID = UUID().uuidString
        let operationRef = db.collection("projectSupervisorAssignmentOperations")
            .document(projectID).collection("actions").document(operationID)
        let supervisorNotificationID = operationID + "_supervisor"
        let supervisorNotificationRef = db.collection("users").document(supervisorID)
            .collection("notifications").document(supervisorNotificationID)
        let initialStudentIDs = initialProject.data()?["studentIDs"] as? [String] ?? []
        let studentNotificationID = operationID + "_student"
        var studentNotificationRefs: [(id: String, ref: FirebaseFirestore.DocumentReference)] = []
        var seenInitialStudents = Set<String>()
        for studentID in initialStudentIDs where !studentID.isEmpty && seenInitialStudents.insert(studentID).inserted {
            studentNotificationRefs.append((
                studentID,
                db.collection("users").document(studentID).collection("notifications").document(studentNotificationID)
            ))
        }
        let preparedStudentRefs = studentNotificationRefs

        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let projectSnapshot = try transaction.getDocument(projectRef)
                guard projectSnapshot.exists, let project = projectSnapshot.data(),
                      project["id"] as? String == projectID,
                      project["status"] as? String == "active",
                      project["cohortID"] as? String == cohortID,
                      var supervisorIDs = project["supervisorIDs"] as? [String],
                      Set(supervisorIDs).count == supervisorIDs.count else {
                    throw Self.failure(.invalidRecord)
                }
                let alreadyAssigned = supervisorIDs.contains(supervisorID)
                guard alreadyAssigned != assigned else { return nil }

                if assigned {
                    let accountSnapshot = try transaction.getDocument(accountRef)
                    let cohortSnapshot = try transaction.getDocument(cohortRef)
                    let participationSnapshot = try transaction.getDocument(participationRef)
                    guard accountSnapshot.data()?["id"] as? String == supervisorID,
                          accountSnapshot.data()?["accountStatus"] as? String == "active",
                          accountSnapshot.data()?["role"] as? String == "supervisor",
                          cohortSnapshot.data()?["isActive"] as? Bool == true,
                          participationSnapshot.data()?["supervisorID"] as? String == supervisorID,
                          participationSnapshot.data()?["cohortID"] as? String == cohortID,
                          participationSnapshot.data()?["status"] as? String == "active" else {
                        throw Self.failure(.assignmentUnavailable)
                    }
                    supervisorIDs.append(supervisorID)
                } else {
                    supervisorIDs.removeAll { $0 == supervisorID }
                }

                let now = FieldValue.serverTimestamp()
                transaction.updateData([
                    "supervisorIDs": supervisorIDs,
                    "supervisorAssignmentOperationID": operationID,
                    "updatedAt": now
                ], forDocument: projectRef)
                transaction.setData([
                    "id": operationID,
                    "projectID": projectID,
                    "supervisorID": supervisorID,
                    "action": assigned ? "add" : "remove",
                    "actorID": coordinatorID,
                    "cohortID": cohortID,
                    "createdAt": now
                ], forDocument: operationRef)
                if assigned {
                    let rawTitle = project["title"] as? String ?? ""
                    let projectTitle = rawTitle.isEmpty ? "your project" : rawTitle
                    transaction.setData([
                        "id": supervisorNotificationID,
                        "recipientID": supervisorID,
                        "title": "Assigned to project",
                        "message": "You were assigned to supervise \(projectTitle).",
                        "destination": "project",
                        "recordID": projectID,
                        "createdAt": now,
                        "readAt": NSNull()
                    ], forDocument: supervisorNotificationRef)

                    let liveStudentIDs = Set((project["studentIDs"] as? [String] ?? []).filter { !$0.isEmpty })
                    guard liveStudentIDs == Set(preparedStudentRefs.map(\.id)) else {
                        throw Self.failure(.assignmentConflict)
                    }
                    for entry in preparedStudentRefs {
                        transaction.setData([
                            "id": studentNotificationID,
                            "recipientID": entry.id,
                            "title": "Supervisor assigned",
                            "message": "An academic supervisor was assigned to \(projectTitle).",
                            "destination": "project",
                            "recordID": projectID,
                            "createdAt": now,
                            "readAt": NSNull()
                        ], forDocument: entry.ref)
                    }
                }
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    private nonisolated static func failure(_ error: ReadError) -> NSError {
        NSError(domain: "ProjectAssignment", code: 1,
                userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
    }
}

struct SubmissionUpdate: Identifiable {
    let id: String
    let title: String
    let submittedAt: Date
    let version: Int
    let review: SubmissionReview?
}

extension FirebaseProjectService {
    func submissionUpdates(projectID: String, studentID: String, milestones: [Milestone]) async throws -> [SubmissionUpdate] {
        let db = Firestore.firestore()
        let submissions = try await db.collection("progressSubmissions")
            .whereField("projectID", isEqualTo: projectID)
            .whereField("studentID", isEqualTo: studentID)
            .getDocuments(source: .server)
        var result: [SubmissionUpdate] = []
        for doc in submissions.documents {
            try Task.checkCancellation()
            guard let date = doc.get("submittedAt") as? Timestamp else { continue }
            guard let milestoneID = doc.get("milestoneID") as? String,
                  let version = doc.get("version") as? Int else { throw FirebaseProjectService.ReadError.invalidRecord }
            let reviews = try await db.collection("submissionReviews")
                .whereField("submissionID", isEqualTo: doc.documentID)
                .getDocuments(source: .server)
            let review = try reviews.documents.map { try $0.data(as: SubmissionReview.self) }
                .max { $0.createdAt < $1.createdAt }
            let stage = milestones.first { $0.id == milestoneID }?.stage
            result.append(SubmissionUpdate(id: doc.documentID, title: stage?.workspaceTitle ?? "Submission",
                                 submittedAt: date.dateValue(), version: version, review: review))
        }
        return result.sorted { ($0.review?.createdAt ?? $0.submittedAt) > ($1.review?.createdAt ?? $1.submittedAt) }
    }
}

extension FirebaseProjectService {
    func achievements(uid: String) async throws -> [EarnedAchievement] {
        guard FirebaseBootstrap.status == .ready else { throw FirebaseAccountService.ServiceError.notConfigured }
        let snapshot = try await Firestore.firestore().collection("users").document(uid)
            .collection("achievements").getDocuments(source: .server)
        return try snapshot.documents.map { document in
            let award = try document.data(as: EarnedAchievement.self)
            guard award.id == document.documentID, award.studentID == uid else { throw ReadError.invalidRecord }
            return award
        }.sorted { $0.awardedAt > $1.awardedAt }
    }
}
