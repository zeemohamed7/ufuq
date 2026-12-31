import FirebaseFirestore
import Foundation
import UfuqModels

/// Prepare immutable data before the retryable offer transaction. Rules recheck
/// enrollment, listing ownership and the template at commit time.
struct PlacementProvisioning: Sendable {
    let project: Project
    let template: JourneyTemplate
    let applicationID: String

    @MainActor
    static func prepare(for application: Application) async throws -> Self {
        let db = Firestore.firestore()
        let uid = application.studentID
        let profile = try await db.collection("studentProfiles").document(uid).getDocument(source: .server)
        guard let cohort = profile.get("cohortID") as? String, !cohort.isEmpty, !cohort.contains("/") else {
            throw problem("Ask your coordinator to check your cohort before accepting.")
        }
        let enrollments = try await db.collection("studentEnrollments")
            .whereField("studentID", isEqualTo: uid)
            .getDocuments(source: .server)
        guard enrollments.documents.contains(where: {
            $0.documentID == uid + "_" + cohort &&
                $0.get("cohortID") as? String == cohort &&
                $0.get("status") as? String == "active"
        }) else {
            throw problem("Ask your coordinator to enrol you in your active CLP cohort before accepting this offer.")
        }
        let sharedID = "opportunity_" + application.opportunityID
        let existing = try await db.collection("projects").document(sharedID).getDocument(source: .server)
        if existing.exists {
            let project = try existing.data(as: Project.self)
            guard project.status == .active, project.cohortID == cohort else {
                throw problem("Ask your coordinator to check the shared placement cohort and status.")
            }
            let pinned = try await db.collection("journeyTemplates").document(project.journeyTemplateID)
                .getDocument(source: .server)
            guard let templateData = pinned.data() else {
                throw problem("The shared placement’s Journey template is unavailable.")
            }
            let template = try FirebaseProjectService.decodeStructure(JourneyTemplate.self, data: templateData)
            guard template.isPublishedVersion(for: project) else {
                throw problem("The shared placement’s Journey template is unavailable.")
            }
            return Self(project: project, template: template, applicationID: application.id)
        }
        let versions = try await db.collection("journeyTemplates")
            .whereField("cohortID", isEqualTo: cohort)
            .whereField("publishedAt", isGreaterThan: Timestamp(seconds: 0, nanoseconds: 0))
            .order(by: "publishedAt", descending: true).limit(to: 1)
            .getDocuments(source: .server)
        guard let version = versions.documents.first else {
            throw problem("Ask your coordinator to publish a CLP structure for your cohort before accepting.")
        }
        let template = try FirebaseProjectService.decodeStructure(JourneyTemplate.self, data: version.data())
        let listing = try await db.collection("opportunities").document(application.opportunityID)
            .getDocument(source: .server)
        guard let title = listing.get("title") as? String,
              let publisher = listing.get("publisherID") as? String,
              let organizationName = listing.get("organizationName") as? String else {
            throw problem("The placement details are unavailable. Please refresh and try again.")
        }
        let partnerOrganizationName = organizationName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !partnerOrganizationName.isEmpty, !partnerOrganizationName.contains("@") else {
            throw problem("The placement’s organisation name is unavailable. Please ask the partner to update the listing.")
        }
        let project = Project(id: sharedID, opportunityID: application.opportunityID, title: title,
                              studentIDs: [uid], supervisorIDs: [], industryPartnerIDs: [publisher] + (listing.get("contactIDs") as? [String] ?? []),
                              coordinatorIDs: [], cohortID: cohort, journeyTemplateID: version.documentID,
                              status: .active, createdAt: Date(), completedAt: nil,
                              industryPartnerOrganizationName: partnerOrganizationName)
        guard template.isPublishedVersion(for: project) else {
            throw problem("Ask your coordinator to check the published CLP structure.")
        }
        return Self(project: project, template: template, applicationID: application.id)
    }

    nonisolated func write(to transaction: Transaction, db: Firestore, student: String) throws {
        let id = project.id
        let slot = db.collection("activePlacements").document(student)
        // Include the slot in the transaction read set for simultaneous responses.
        _ = try transaction.getDocument(slot)
        let account = try transaction.getDocument(db.collection("users").document(student))
        let name = (account.get("displayName") as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let timestamp = FieldValue.serverTimestamp()
        var fields = try Firestore.Encoder().encode(project)
        fields["createdAt"] = timestamp
        let projectRef = db.collection("projects").document(id)
        let existing = try transaction.getDocument(projectRef)
        // Keep the published Timestamp intact. Decoding through Date and encoding
        // it again can round fractional seconds and fail exact rule comparisons.
        let published = try transaction.getDocument(db.collection("journeyTemplates").document(project.journeyTemplateID))
        guard let publishedStages = published.get("stages") as? [[String: Any]],
              publishedStages.count == template.stages.count else {
            throw Self.problem("The placement’s Journey template changed. Please retry acceptance.")
        }
        transaction.setData(["projectID": id], forDocument: slot)
        if existing.exists {
            guard existing.get("cohortID") as? String == project.cohortID,
                  existing.get("journeyTemplateID") as? String == project.journeyTemplateID,
                  existing.get("status") as? String == "active" else {
                throw Self.problem("The shared placement changed. Please retry acceptance.")
            }
            transaction.updateData(["studentIDs": FieldValue.arrayUnion([student])], forDocument: projectRef)
        } else {
            transaction.setData(fields, forDocument: projectRef)
        }
        if let name, !name.isEmpty, !name.contains("@") {
            transaction.setData(["displayName": name],
                                forDocument: projectRef.collection("studentDisplay").document(student))
        }
        transaction.setData([
            "id": applicationID, "applicationID": applicationID, "projectID": id, "studentID": student, "joinedAt": timestamp
        ], forDocument: db.collection("projectMemberships").document(applicationID))
        for (index, stage) in template.stages.enumerated() {
            let key = applicationID + "_stage_" + String(index)
            let milestone = Milestone(id: key, projectID: id, studentID: student, stage: stage.stage,
                                      instructions: stage.instructions, requiredEvidence: stage.requiredEvidence,
                                      dueAt: stage.dueDate, moodleURL: nil, reviewerID: "",
                                      status: index == 0 ? .inProgress : .upcoming,
                                      exemptionReason: nil, approvedAt: nil)
            var record = try Firestore.Encoder().encode(milestone)
            if let due = publishedStages[index]["dueDate"] as? Timestamp {
                record["dueAt"] = due
            } else if let seconds = publishedStages[index]["dueDate"] as? Double {
                // Legacy templates store seconds since Apple's reference date;
                // their rule contract compares integer Unix milliseconds.
                let milliseconds = Int64((seconds + 978_307_200) * 1_000)
                record["dueAt"] = Timestamp(seconds: milliseconds / 1_000,
                                             nanoseconds: Int32(milliseconds % 1_000) * 1_000_000)
            }
            record["applicationID"] = applicationID
            record["stageIndex"] = index
            transaction.setData(record, forDocument: db.collection("milestones").document(key))
        }
    }

    private static func problem(_ message: String) -> NSError {
        NSError(domain: "Placements", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
