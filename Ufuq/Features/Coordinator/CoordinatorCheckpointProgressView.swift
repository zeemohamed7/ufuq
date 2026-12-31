import FirebaseFirestore
import SwiftUI
import UfuqModels

struct CoordinatorCheckpointProgressView: View {
    let item: CoordinatorOverdueCheckpointItem
    let isDemo: Bool
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(ChatInboxStore.self) private var inbox: ChatInboxStore?
    @State private var room: ProjectRoom?
    @State private var openingChat = false
    @State private var chatFailed = false
    @State private var project: Project?
    @State private var submissions: [ProgressSubmission] = []
    @State private var reviews: [SubmissionReview] = []
    @State private var loading = true
    @State private var error: String?
    @State private var preview: ProgressSubmission?

    private var latest: ProgressSubmission? { submissions.first }
    private var latestReview: SubmissionReview? {
        guard let latest else { return nil }
        return reviews.filter { $0.submissionID == latest.id }.max { $0.createdAt < $1.createdAt }
    }

    private var status: String {
        if let latestReview {
            return latestReview.decision == .approved ? "Approved" : "Changes requested"
        }
        if latest != nil { return "Awaiting review" }
        return item.statusBadgeText.contains("OVERDUE") ? "Overdue" : item.milestoneStatusTitle
    }

    private var statusTint: Color {
        if latestReview?.decision == .approved { return UfuqTheme.success }
        if latestReview?.decision == .changesRequested || status == "Overdue" { return UfuqTheme.destructive }
        return UfuqTheme.action
    }

    var body: some View {
        WorkspacePage(title: "Checkpoint progress") {
            identity
            if !isDemo, authentication.role == .coordinator, let project,
               project.status == .active, project.studentIDs.contains(item.student.id) {
                Button {
                    Task { await messageStudent() }
                } label: {
                    Label(openingChat ? "Opening chat…" : "Message student", systemImage: "message")
                }
                .buttonStyle(DirectoryGlassButtonStyle())
                .disabled(openingChat)
                .accessibilityHint("Opens a private chat with \(item.student.label)")
                if chatFailed {
                    Text("Couldn’t open the chat. Check your connection and try again.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                }
            }
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: "doc.text")
                        .font(.title2)
                        .foregroundStyle(UfuqTheme.action)
                        .frame(width: 44, height: 44)
                        .background(UfuqTheme.action.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.stageName).font(.caption.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
                        Text(item.milestoneTitle).font(.title3.bold())
                            .accessibilityAddTraits(.isHeader)
                        CheckpointStatusLabel(title: status, tint: statusTint)
                            .redacted(reason: loading ? .placeholder : [])
                            .accessibilityHidden(loading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                if let due = item.dueAt {
                    Label("Due \(due.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
                CheckpointApprovalProgress(approved: item.approvedMilestonesCount, applicable: item.applicableMilestonesCount)
            }
            .padding(UfuqTheme.spacing)
            .ufuqGlass(tint: UfuqTheme.accent.opacity(0.10))

            CheckpointProgressSection(title: "Submission") {
                if loading {
                    documentRow("Project proposal.pdf", subtitle: "Revision 1 · Awaiting review")
                        .redacted(reason: .placeholder).accessibilityHidden(true)
                } else if let latest {
                    if latest.evidence.isEmpty {
                        ReflectionResponses(submission: latest)
                    } else {
                        Button { preview = latest } label: {
                            documentRow(latest.evidence.first?.fileName ?? "Supporting evidence",
                                        subtitle: "Revision \(latest.version) · \(status)")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Preview \(latest.evidence.first?.fileName ?? "submission")")
                    }
                    if let latestReview, !latestReview.feedback.isEmpty {
                        Text(latestReview.feedback).font(.subheadline).textSelection(.enabled)
                    }
                } else if error == nil {
                    Text("Nothing submitted yet.").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                if let error {
                    Text(error).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                    Button("Try again") { Task { await load() } }.frame(minHeight: 44)
                }
            }

            CheckpointProgressSection(title: "Progress history") {
                if loading {
                    historyRow("Proposal submitted", detail: "Revision 1", icon: "clock")
                        .redacted(reason: .placeholder).accessibilityHidden(true)
                    Divider()
                    historyRow("Supervisor feedback", detail: "Review date", icon: "text.bubble")
                        .redacted(reason: .placeholder).accessibilityHidden(true)
                } else if submissions.isEmpty && error == nil {
                    Text("No progress history yet.").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                } else {
                    ForEach(submissions) { submission in
                        historyRow("Revision \(submission.version) submitted",
                                   detail: submission.submittedAt?.formatted(date: .abbreviated, time: .shortened) ?? "",
                                   icon: "doc.text")
                        ForEach(reviews.filter { $0.submissionID == submission.id }.sorted { $0.createdAt > $1.createdAt }) { review in
                            historyRow(review.decision == .approved ? "Approved" : "Changes requested",
                                       detail: review.createdAt.formatted(date: .abbreviated, time: .shortened),
                                       icon: review.decision == .approved ? "checkmark.circle" : "text.bubble")
                            if !review.feedback.isEmpty {
                                Text(review.feedback).font(.subheadline).textSelection(.enabled)
                            }
                        }
                    }
                }
            }

            if let project {
                NavigationLink {
                    JourneyMilestonesView(project: project, presentation: .pushed, initialStudentID: item.student.id)
                } label: {
                    HStack {
                        Label("Open student journey", systemImage: "map")
                        Spacer()
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(UfuqTheme.contentSpacing)
                    .frame(minHeight: 52)
                    .ufuqGlass(interactive: true)
                }
                .buttonStyle(.plain)
            } else if loading {
                Text("Open student journey").frame(maxWidth: .infinity, minHeight: 52)
                    .ufuqGlass().redacted(reason: .placeholder).accessibilityHidden(true)
            }
        }
        .navigationDestination(item: $room) { conversation in
            ProjectDiscussionView(projectID: item.projectID, room: conversation)
        }
        .task(id: item.id) { await load() }
        .sheet(item: $preview) { submission in ProposalPDFPreview(submission: submission) }
    }

    @MainActor private func messageStudent() async {
        guard !openingChat, let account = authentication.account,
              authentication.role == .coordinator, account.id != item.student.id else { return }
        openingChat = true
        chatFailed = false
        defer { openingChat = false }
        do {
            let conversation = try await ProjectRoom.open(
                project: item.projectID, members: [account.id, item.student.id],
                title: "", coordinator: account
            )
            guard authentication.account?.id == account.id, authentication.role == .coordinator else { return }
            room = conversation
            await inbox?.refresh()
        } catch {
            chatFailed = true
        }
    }

    private var identity: some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            UserAvatar(userID: item.student.id, name: item.student.label, size: 56)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.student.label).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text(item.projectTitle).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                Label(item.supervisorSummary, systemImage: "person.crop.circle")
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func documentRow(_ title: String, subtitle: String) -> some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: "doc.text").font(.title2).foregroundStyle(UfuqTheme.action).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "eye").font(.title3).foregroundStyle(UfuqTheme.action).accessibilityHidden(true)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private func historyRow(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: icon).font(.title3).foregroundStyle(UfuqTheme.action)
                .frame(width: 36, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(UfuqTheme.secondaryText) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }

    @MainActor
    private func load() async {
        loading = true
        error = nil
        project = nil
        submissions = []
        reviews = []
        defer { loading = false }
        guard !isDemo, let uid = authentication.account?.id, authentication.role == .coordinator else {
            error = "Sign in as a coordinator to view this checkpoint."
            return
        }
        do {
            let loadedProject = try await FirebaseProjectMessagingService().project(id: item.projectID)
            let snapshot = try await Firestore.firestore().collection("progressSubmissions")
                .whereField("projectID", isEqualTo: item.projectID)
                .whereField("studentID", isEqualTo: item.student.id)
                .whereField("milestoneID", isEqualTo: item.milestoneID)
                .getDocuments(source: .server)
            let loadedSubmissions = try snapshot.documents.filter { $0.data()["submittedAt"] is Timestamp }
                .map { document in
                    let value = try document.data(as: ProgressSubmission.self)
                    guard value.id == document.documentID else { throw FirebaseProjectService.ReadError.invalidRecord }
                    return value
                }.sorted { $0.version > $1.version }
            var loadedReviews: [SubmissionReview] = []
            for submission in loadedSubmissions {
                let snapshot = try await Firestore.firestore().collection("submissionReviews")
                    .whereField("submissionID", isEqualTo: submission.id).getDocuments(source: .server)
                loadedReviews += try snapshot.documents.map { try $0.data(as: SubmissionReview.self) }
            }
            guard !Task.isCancelled, authentication.account?.id == uid, authentication.role == .coordinator else { return }
            project = loadedProject
            submissions = loadedSubmissions
            reviews = loadedReviews
        } catch {
            guard !Task.isCancelled, authentication.account?.id == uid else { return }
            self.error = error.localizedDescription
        }
    }
}
