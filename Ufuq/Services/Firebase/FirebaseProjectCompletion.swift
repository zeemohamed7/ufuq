import FirebaseFirestore
import UfuqModels

/// Retryable after a lost connection. Rules verify every stage, receipt and roster change.
@MainActor
enum FirebaseProjectCompletion {
    static func reconcile(projectID: String, studentID: String, receiptID: String? = nil) async throws {
        let db = Firestore.firestore()
        let ref = db.collection("projects").document(projectID)
        let project = try await ref.getDocument(source: .server)
        guard project.get("status") as? String == "active",
              !(project.get("signedStudentIDs") as? [String] ?? []).contains(studentID) else { return }
        let snapshot = try await db.collection("milestones").whereField("projectID", isEqualTo: projectID)
            .getDocuments(source: .server)
        let stages = try snapshot.documents.filter { $0.get("studentID") as? String == studentID }
            .map { try $0.data(as: Milestone.self) }
        guard stages.allSatisfy({ $0.status == .approved || $0.status == .notApplicable }),
              let landing = stages.first(where: { $0.stage == .landing && $0.status == .approved }),
              let sid = landing.currentSubmissionID, receiptID == nil || receiptID == sid,
              let receipt = try await PartnerProjectApprovalService.decision(submissionID: sid),
              receipt.kind == .finalSignOff, receipt.studentID == studentID, receipt.projectID == projectID else { return }

        let proof = ref.collection("completionProofs").document(studentID)
        var count = try await proof.getDocument(source: .server).get("count") as? Int ?? 0
        while count < stages.count {
            count = min(stages.count, count + 4)
            try await proof.setData(["count": count])
        }
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let current = try transaction.getDocument(ref)
                var signed = current.get("signedStudentIDs") as? [String] ?? []
                guard current.get("status") as? String == "active",
                      let students = current.get("studentIDs") as? [String],
                      students.contains(studentID), !signed.contains(studentID) else { return nil }
                signed.append(studentID)
                var update: [String: Any] = ["signedStudentIDs": signed, "lastSignOffID": sid]
                if Set(signed) == Set(students) {
                    update["status"] = "completed"
                    update["completedAt"] = FieldValue.serverTimestamp()
                }
                transaction.updateData(update, forDocument: ref)
            } catch let failure { error?.pointee = failure as NSError }
            return nil
        }
    }
}
