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
    @State private var selectedSkills: Set<SkillCluster> = []
    @State private var error: String?
    @State private var saving = false
    @State private var decision: ReviewDecision?
    @State private var showingReviewConfirmation = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        WorkspacePage(title: title) {
            if let submission {
                CheckpointProgressSection(title: "Revision \(submission.version)") {
                    if let submittedAt = submission.submittedAt {
                        Text("Submitted \(submittedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    if isReflection || submission.fieldResponses != nil { ReflectionResponses(submission: submission) }
                    if let pdf {
                        ExpandablePDFPreview(document: pdf,
                            fileName: submission.evidence.first?.fileName ?? "Supporting evidence")
                    }
                }
                PartnerMilestoneDecisionStatus(milestoneID: milestoneID)
                CheckpointProgressSection(title: "Supervisor feedback") {
                    TextField("Feedback", text: $feedback, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.plain)
                        .disabled(saving)
                }
                skillSelection
                Button("Approve submission") { Task { await save(.approved, submission: submission) } }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .disabled(saving || decision != nil || feedback.count > 5000)
                Button("Request revision") { Task { await save(.changesRequested, submission: submission) } }
                    .buttonStyle(WorkspaceActionStyle(pill: true))
                    .disabled(saving || decision != nil || feedback.count > 5000 || feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if error == nil {
                Text("Loading submission…").foregroundStyle(UfuqTheme.secondaryText)
            }
            if let error {
                Text(error).foregroundStyle(UfuqTheme.destructive)
                if submission == nil { Button("Try again") { Task { await load() } } }
            }
        }
        .task(id: milestoneID) { await load() }
        .alert(decision == .approved ? "Submission approved" : "Revision requested",
               isPresented: $showingReviewConfirmation) {
            Button("OK") {
                dismiss()
                Task { await onReviewed() }
            }
        } message: {
            Text(decision == .approved ? "Your approval has been recorded." : "Your revision request has been recorded.")
        }
    }

    private var skillSelection: some View {
        CheckpointProgressSection(title: "Skills demonstrated") {
            Text("Select any skills shown in this submission. Only approval verifies them in Horizon.")
                .font(.subheadline).foregroundStyle(.secondary)
            SupervisorSkillPicker(selectedSkills: $selectedSkills)
                .disabled(saving)
        }
    }

    private func load() async {
        error = nil
        submission = nil
        pdf = nil
        decision = nil
        selectedSkills = []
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
                                                   selectedSkills: selectedSkills)
            self.decision = decision
            showingReviewConfirmation = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SupervisorSkillPicker: View {
    @Binding var selectedSkills: Set<SkillCluster>

    var body: some View {
        VStack(spacing: 0) {
            ForEach(SkillCluster.allCases, id: \.self) { skill in
                let selected = selectedSkills.contains(skill)
                Button {
                    if selected { selectedSkills.remove(skill) } else { selectedSkills.insert(skill) }
                } label: {
                    HStack {
                        Text(skill.horizonTitle).font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? UfuqTheme.action : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
