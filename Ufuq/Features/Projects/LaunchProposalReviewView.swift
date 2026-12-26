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
    @State private var error: String?
    @State private var saving = false
    @State private var decision: ReviewDecision?

    var body: some View {
        WorkspacePage(title: title) {
            if let decision {
                Label(decision == .approved ? "Submission approved" : "Revision requested", systemImage: "checkmark.circle")
                    .font(.headline)
            } else if let submission {
                CheckpointProgressSection(title: "Revision \(submission.version)") {
                    if let submittedAt = submission.submittedAt {
                        Text("Submitted \(submittedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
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
                }
                Button("Approve submission") { Task { await save(.approved, submission: submission) } }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .disabled(saving || feedback.count > 5000)
                Button("Request revision") { Task { await save(.changesRequested, submission: submission) } }
                    .buttonStyle(WorkspaceActionStyle(pill: true))
                    .disabled(saving || feedback.count > 5000 || feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if error == nil {
                Text("Loading submission…").foregroundStyle(UfuqTheme.secondaryText)
            }
            if let error {
                Text(error).foregroundStyle(UfuqTheme.destructive)
                if submission == nil { Button("Try again") { Task { await load() } } }
            }
        }
        .task(id: milestoneID) { await load() }
    }

    private func load() async {
        error = nil
        do {
            let current = try await LaunchProposalService.current(milestoneID: milestoneID)
            if !current.evidence.isEmpty {
                let data = try await LaunchProposalService.pdf(current)
                guard let document = PDFDocument(data: data), document.pageCount > 0 else {
                    throw LaunchProposalService.Failure("The submitted PDF could not be opened.")
                }
                pdf = document
            }
            submission = current
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save(_ decision: ReviewDecision, submission: ProgressSubmission) async {
        guard !saving else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await LaunchProposalService.review(submission, decision: decision, feedback: feedback)
            self.decision = decision
            await onReviewed()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
