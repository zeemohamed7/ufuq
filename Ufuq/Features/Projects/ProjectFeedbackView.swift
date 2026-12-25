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

    @State private var search = ""
    @State private var filter = Filter.all

    private enum Filter: String, CaseIterable {
        case all = "All", pending = "Pending", changes = "Changes", approved = "Approved"

        var symbol: String {
            switch self {
            case .all: "tray"
            case .pending: "clock"
            case .changes: "arrow.counterclockwise"
            case .approved: "checkmark.circle"
            }
        }
    }

    private struct Update: Identifiable {
        let id: String
        let title: String
        let submittedAt: Date
        let version: Int
        let review: SubmissionReview?

        var status: Filter {
            switch review?.decision {
            case .approved: .approved
            case .changesRequested: .changes
            case nil: .pending
            }
        }

        func matches(_ query: String) -> Bool {
            if query.isEmpty || title.localizedStandardContains(query) { return true }
            guard let review else { return false }
            return review.feedback.localizedStandardContains(query) ||
                review.requestedChanges.contains { $0.localizedStandardContains(query) } ||
                review.verifiedSkills.contains { $0.displayName.localizedStandardContains(query) }
        }
    }

    private var identity: String {
        "\(project.id)/\(studentID)/\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")"
    }

    var body: some View {
        WorkspacePage(title: "Updates & feedback") {
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if session.role == .supervisor, let studentName {
                    Text(studentName).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if loading {
                UfuqLoadingView("Loading updates…").frame(maxWidth: .infinity)
            } else if failed {
                UfuqGlassCard {
                    Label("Couldn’t load updates", systemImage: "exclamationmark.triangle").font(.headline)
                    Text("Check your connection and project access.").font(.subheadline).foregroundStyle(.secondary)
                    Button("Try again") { Task { await load() } }.buttonStyle(DirectoryGlassButtonStyle())
                }
            } else if updates.isEmpty {
                ContentUnavailableView("No updates yet", systemImage: "text.bubble",
                                       description: Text("Submitted milestones and supervisor feedback will appear here."))
            } else {
                history
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: search) { visibleCount = 10 }
        .onChange(of: filter) { visibleCount = 10 }
        .task(id: identity) {
            search = ""
            filter = .all
            visibleCount = 10
            await load()
        }
        .refreshable { await load() }
    }

    private var history: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = updates.filter { $0.matches(query) }
        let counts = Dictionary(grouping: matches, by: \.status).mapValues(\.count)
        let results = matches.filter { filter == .all || $0.status == filter }
        return VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqSearchField(title: "Search milestones or feedback", text: $search)
            UfuqFilterBar(label: "Review status", selection: $filter, options: Filter.allCases,
                          title: { option in
                let count = option == .all ? matches.count : counts[option, default: 0]
                return "\(option.rawValue) \(count)"
            }, symbol: { $0.symbol })

            if results.isEmpty {
                ContentUnavailableView {
                    Label("No matching updates", systemImage: "magnifyingglass")
                } actions: {
                    Button("Clear filters") {
                        search = ""
                        filter = .all
                    }
                }
            } else {
                LazyVStack(spacing: UfuqTheme.contentSpacing) {
                    ForEach(results.prefix(visibleCount)) { update in
                        updateCard(update)
                    }
                }
                if results.count > 10 {
                    UfuqPaginationControl(visibleCount: $visibleCount, total: results.count, pageSize: 10)
                }
            }
        }
    }

    private func updateCard(_ update: Update) -> some View {
        UfuqGlassCard {
            HStack(alignment: .firstTextBaseline) {
                Text(update.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Version \(update.version)").font(.caption).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    badge(update).fixedSize()
                    Spacer()
                    submittedDate(update).fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    badge(update)
                    submittedDate(update)
                }
            }
            if let review = update.review {
                Divider()
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Reviewed \(review.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                    if !review.feedback.isEmpty {
                        Text(review.feedback).textSelection(.enabled)
                    }
                }
                if !review.requestedChanges.isEmpty {
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        Text("Requested changes").font(.subheadline.bold())
                        ForEach(review.requestedChanges.indices, id: \.self) { index in
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(index + 1).").foregroundStyle(UfuqTheme.action)
                                Text(review.requestedChanges[index]).textSelection(.enabled)
                            }
                        }
                    }
                }
                if !review.verifiedSkills.isEmpty {
                    Label("Verified skills", systemImage: "checkmark.seal")
                        .font(.subheadline.bold())
                        .foregroundStyle(SupervisionToneStyle.color(for: .approved, colorScheme: scheme))
                    Text(review.verifiedSkills.map(\.displayName).joined(separator: ", ")).font(.subheadline)
                }
            }
        }
    }

    private func submittedDate(_ update: Update) -> some View {
        Text("Submitted \(update.submittedAt.formatted(date: .abbreviated, time: .shortened))")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func badge(_ update: Update) -> some View {
        let title: String
        let tone: SupervisionTone
        switch update.review?.decision {
        case .approved:
            title = "Approved"
            tone = .approved
        case .changesRequested:
            title = "Changes requested"
            tone = .revision
        case nil:
            title = "Awaiting review"
            tone = .review
        }
        return SupervisionStatusBadge(text: title, color: SupervisionToneStyle.color(for: tone, colorScheme: scheme))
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
