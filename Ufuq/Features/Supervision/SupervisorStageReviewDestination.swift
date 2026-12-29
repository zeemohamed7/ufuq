import FirebaseFirestore
import SwiftUI
import UfuqModels

/// Resolves the selected planet's actual milestone and submitted revisions on demand.
struct SupervisorStageReviewDestination: View {
    let milestone: Milestone
    let student: AssignedStudentRecord
    let isDemo: Bool
    let title: String
    @Environment(AuthenticatedSession.self) private var session
    @State private var item: SupervisorMoodleItem?
    @State private var error: String?

    var body: some View {
        Group {
            if let item {
                SupervisorMoodleSubmissionView(item: item, isDemo: isDemo)
            } else {
                WorkspacePage(title: "Review submission") {
                    if let error {
                        UfuqFeedback(kind: .error, message: error) { Task { await load() } }
                    } else {
                        UfuqLoadingView("Loading stage evidence…")
                    }
                }
            }
        }
        .task(id: "\(milestone.id)/\(session.account?.id ?? "")") { await load() }
    }

    @MainActor private func load() async {
        item = nil
        error = nil
        if isDemo {
            if milestone.id == student.currentMilestoneID {
                item = SupervisorMoodleItem(student: student)
            } else {
                error = "Open a live student record to review this stage’s evidence."
            }
            return
        }
        guard session.role == .supervisor, let uid = session.account?.id else {
            error = "Sign in as the assigned supervisor to review submissions."
            return
        }
        do {
            let db = Firestore.firestore()
            let snapshot = try await db.collection("milestones").document(milestone.id).getDocument(source: .server)
            let current = try snapshot.data(as: Milestone.self)
            guard current.id == snapshot.documentID, current.projectID == student.projectID,
                  current.studentID == student.studentID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            let documents = try await db.collection("progressSubmissions")
                .whereField("projectID", isEqualTo: current.projectID)
                .whereField("milestoneID", isEqualTo: current.id)
                .getDocuments(source: .server)
            let revisions = try documents.documents.compactMap { document -> ProgressSubmissionSummary? in
                guard let submittedAt = document.data()["submittedAt"], !(submittedAt is NSNull) else { return nil }
                let record = try document.data(as: ProgressSubmission.self)
                guard record.id == document.documentID, record.projectID == current.projectID,
                      record.milestoneID == current.id, record.studentID == current.studentID else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                return SupervisorDashboardService.makeSubmissionSummary(record)
            }.sorted { $0.version > $1.version }
            try Task.checkCancellation()
            guard session.account?.id == uid, session.role == .supervisor else { return }
            let tone: SupervisionTone = switch current.status {
            case .approved: .approved
            case .changesRequested: .revision
            case .pendingReview: .review
            default: .active
            }
            item = SupervisorMoodleItem(projectID: current.projectID, studentID: current.studentID,
                milestoneID: current.id, milestoneStatus: current.status,
                studentLabel: student.studentLabel, projectTitle: student.projectTitle,
                stageName: current.stage.workspaceName, milestoneTitle: title,
                statusLabel: current.status.workspaceTitle, statusTone: tone,
                statusHeadline: current.status.workspaceTitle, detailsText: current.instructions,
                dueAt: current.dueAt, moodleURL: current.moodleURL,
                submission: revisions.first, revisions: revisions)
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
