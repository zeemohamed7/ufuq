import PDFKit
import SwiftUI
import UfuqModels

struct LaunchProposalReviewView: View {
    let milestoneID: String
    let title: String
    let isReflection: Bool
    let onReviewed: () async -> Void
    @State private var submission: ProgressSubmission?
    @State private var pdf: PDFDocument?
    @State private var feedback = ""
    @State private var selectedSkills: Set<SkillCluster>?
    @State private var error: String?
    @State private var saveError: String?
    @State private var saving = false
    @State private var decision: ReviewDecision?

    var body: some View {
        WorkspacePage(title: title) {
            if let decision {
                UfuqFeedback(kind: .success, message: decision == .approved ? "Submission approved" : "Revision requested")
            } else if let submission {
                CheckpointProgressSection(title: "Revision \(submission.version)") {
                    if let submittedAt = submission.submittedAt {
                        Text("Submitted \(submittedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if isReflection { ReflectionResponses(submission: submission) }
                    if let pdf {
                        Label(submission.evidence.first?.fileName ?? "Supporting evidence", systemImage: "doc.text")
                            .font(.subheadline.weight(.semibold))
                        CVPDFView(document: pdf)
                            .frame(minHeight: 380)
                            .clipShape(RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    }
                }
                CheckpointProgressSection(title: "Supervisor feedback") {
                    TextField("Feedback", text: $feedback, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.plain)
                        .disabled(saving)
                }
                skillSelection
                let missingFeedback = feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let tooLong = feedback.count > 5000
                if saving {
                    ProgressView("Saving review…")
                } else if tooLong {
                    Text("Shorten your feedback to 5,000 characters or fewer.")
                        .font(.footnote).foregroundStyle(UfuqTheme.destructive)
                } else if missingFeedback {
                    Text("Add feedback to request a revision.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                VStack(spacing: UfuqTheme.contentSpacing) {
                    Button("Approve submission") { Task { await save(.approved, submission: submission) } }
                        .buttonStyle(UfuqActionButtonStyle(emphasis: .primary))
                    Button("Request revision") { Task { await save(.changesRequested, submission: submission) } }
                        .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
                        .disabled(missingFeedback)
                }
                .disabled(saving || tooLong)
            } else if error == nil {
                UfuqLoadingView("Loading submission…")
            }
            if let error {
                UfuqFeedback(kind: .error, message: error) { Task { await load() } }
            }
        }
        .alert("Couldn’t save review", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
        .task(id: milestoneID) { await load() }
    }

    private var skillSelection: some View {
        UfuqGlassCard {
            SupervisorSkillSelection(
                selection: $selectedSkills,
                guidance: "Select the skills to verify in Horizon when you approve this submission."
            )
        }
        .disabled(saving)
    }

    private func load() async {
        error = nil
        submission = nil
        pdf = nil
        decision = nil
        selectedSkills = nil
        feedback = ""
        do {
            let current = try await LaunchProposalService.current(milestoneID: milestoneID)
            if !current.evidence.isEmpty {
                let data = try await LaunchProposalService.pdf(current)
                guard let document = PDFDocument(data: data), document.pageCount > 0 else {
                    throw LaunchProposalService.Failure("The submitted PDF could not be opened.")
                }
                pdf = document
            }
            try Task.checkCancellation()
            submission = current
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func save(_ decision: ReviewDecision, submission: ProgressSubmission) async {
        guard !saving, self.decision == nil else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await LaunchProposalService.review(submission, decision: decision, feedback: feedback,
                                                   selectedSkills: selectedSkills ?? [])
            self.decision = decision
            await onReviewed()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
