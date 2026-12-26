import FirebaseFirestore
import SwiftUI
import UfuqModels

/// A read-only history of submitted versions and their recorded reviews.
struct ProjectFeedbackView: View {
    let project: Project
    let studentID: String
    let studentName: String?
    let milestones: [Milestone]
    @Environment(AuthenticatedSession.self) private var session
    @Environment(\.colorScheme) private var scheme
    @State private var updates: [Update] = []
    @State private var loading = true
    @State private var failed = false
    @State private var visibleCount = 10

    private struct Update: Identifiable {
        let id: String
        let title: String
        let submittedAt: Date
        let version: Int
        let review: SubmissionReview?
    }

    private var identity: String {
        "\(project.id)/\(studentID)/\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")"
    }

    var body: some View {
        WorkspacePage(title: "Updates & feedback") {
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title).font(.headline)
                if let studentName { Text(studentName).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText) }
            }
            if loading {
                ProgressView("Loading updates…").frame(maxWidth: .infinity)
            } else if failed {
                ContentUnavailableView("Couldn’t load updates", systemImage: "exclamationmark.triangle",
                                       description: Text("Check your connection and project access."))
                Button("Try again") { Task { await load() } }.buttonStyle(UfuqPrimaryButtonStyle())
            } else if updates.isEmpty {
                ContentUnavailableView("No updates yet", systemImage: "text.bubble",
                                       description: Text("Submitted milestones and supervisor feedback will appear here."))
            } else {
                UfuqGlassCard {
                    ForEach(updates.prefix(visibleCount)) { update in
                        if update.id != updates.first?.id { Divider() }
                        row(update)
                    }
                }
                if updates.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: updates.count, pageSize: 10)
                }
            }
        }
        .task(id: identity) { await load() }
        .refreshable { await load() }
    }

    private func row(_ update: Update) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("\(update.title) · v\(update.version)").font(.headline)
            Text("Submitted \(update.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            if let review = update.review {
                let approved = review.decision == .approved
                Label(approved ? "Approved" : "Changes requested",
                      systemImage: approved ? "checkmark.circle" : "arrow.counterclockwise")
                    .font(.subheadline.bold())
                    .foregroundStyle(SupervisionToneStyle.color(for: approved ? .approved : .revision, colorScheme: scheme))
                Text(review.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                if !review.feedback.isEmpty { Text(review.feedback).textSelection(.enabled) }
                ForEach(review.requestedChanges.indices, id: \.self) { index in
                    Text("• \(review.requestedChanges[index])")
                }
                if !review.verifiedSkills.isEmpty {
                    Text("Verified skills · \(review.verifiedSkills.map(\.displayName).joined(separator: ", "))")
                        .font(.subheadline)
                }
            } else {
                Label("Awaiting review", systemImage: "clock").font(.subheadline)
            }
        }
    }

    @MainActor private func load() async {
        let key = identity
        loading = true
        failed = false
        updates = []
        defer { if identity == key && !Task.isCancelled { loading = false } }
        guard let uid = session.account?.id, project.studentIDs.contains(studentID),
              (session.role == .student && uid == studentID) ||
              (session.role == .supervisor && project.supervisorIDs.contains(uid)) else {
            failed = true
            return
        }
        do {
            let db = Firestore.firestore()
            let submissions = try await db.collection("progressSubmissions")
                .whereField("projectID", isEqualTo: project.id)
                .whereField("studentID", isEqualTo: studentID)
                .getDocuments(source: .server)
            var result: [Update] = []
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
                result.append(Update(id: doc.documentID, title: stage?.workspaceTitle ?? "Submission",
                                     submittedAt: date.dateValue(), version: version, review: review))
            }
            guard key == identity, !Task.isCancelled else { return }
            updates = result.sorted { ($0.review?.createdAt ?? $0.submittedAt) > ($1.review?.createdAt ?? $1.submittedAt) }
        } catch {
            if key == identity && !Task.isCancelled { failed = true }
        }
    }
}
