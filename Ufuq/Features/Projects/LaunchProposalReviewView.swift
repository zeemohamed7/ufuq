import PDFKit
import SwiftUI
import UfuqModels

struct LaunchProposalReviewView: View {
    let milestoneID: String
    let onReviewed: () async -> Void
    @State private var submission: ProgressSubmission?
    @State private var pdf: PDFDocument?
    @State private var feedback = ""
    @State private var error: String?
    @State private var saving = false
    @State private var decision: ReviewDecision?

    var body: some View {
        WorkspacePage(title: "Project Proposal") {
            if let decision {
                Label(decision == .approved ? "Proposal approved" : "Revision requested", systemImage: "checkmark.circle")
                    .font(.headline)
            } else if let submission, let pdf {
                Text(submission.evidence.first?.fileName ?? "Project Proposal")
                    .font(.headline)
                CVPDFView(document: pdf)
                    .frame(minHeight: 380)
                TextField("Feedback", text: $feedback, axis: .vertical)
                    .lineLimit(3...6)
                    .textFieldStyle(.roundedBorder)
                Button("Approve proposal") { Task { await save(.approved, submission: submission) } }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .disabled(saving || feedback.count > 5000)
                Button("Request revision") { Task { await save(.changesRequested, submission: submission) } }
                    .buttonStyle(WorkspaceActionStyle(pill: true))
                    .disabled(saving || feedback.count > 5000 || feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if error == nil {
                Text("Loading proposal…").foregroundStyle(.secondary)
            }
            if let error {
                Text(error).foregroundStyle(UfuqTheme.destructive)
                if pdf == nil { Button("Try again") { Task { await load() } } }
            }
        }
        .task(id: milestoneID) { await load() }
    }

    private func load() async {
        error = nil
        do {
            let current = try await LaunchProposalService.current(milestoneID: milestoneID)
            let data = try await LaunchProposalService.pdf(current)
            guard let document = PDFDocument(data: data), document.pageCount > 0 else {
                throw LaunchProposalService.Failure("The submitted PDF could not be opened.")
            }
            submission = current
            pdf = document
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
