import FirebaseFirestore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import UfuqModels

struct LaunchMilestoneView: View {
    let milestone: Milestone
    let timeline: JourneyTimeline
    let onSubmitted: () async -> Void
    @State private var completedWork = ""
    @State private var nextAction = ""
    @State private var individualContribution = ""
    @State private var showingPicker = false
    @State private var selectedFile: CVFile?
    @State private var submitting = false
    @State private var submissionError: String?
    @State private var submitted = false
    @Environment(\.dismiss) private var dismiss
    @State private var history: [Revision]?
    @State private var historyFailed = false
    @State private var previewRevision: Revision?

    private struct Revision: Identifiable {
        let submission: ProgressSubmission
        let reviews: [SubmissionReview]
        var id: String { submission.id }
    }

    private var isReflection: Bool { milestone.stage.isBiweeklyReflection }
    private var reviewedPrerequisite: Milestone? {
        timeline.milestones.first {
            $0.stage == milestone.stage.submissionPrerequisite && ($0.status == .approved || $0.status == .changesRequested ||
                                    ($0.currentVersion ?? 0) > 1 || (!isReflection && $0.status == .notApplicable))
        }
    }
    private var evidenceRequired: Bool {
        !isReflection || milestone.stage == .firstContact || milestone.stage == .checkpoint
    }
    private var openForSubmission: Bool {
        !submitted && (milestone.status == .inProgress || milestone.status == .changesRequested ||
                       (milestone.stage != .launch && milestone.status == .upcoming))
    }
    private var validReflection: Bool {
        [completedWork, nextAction, individualContribution].allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 5000
        }
    }

    var body: some View {
        NavigationStack {
            WorkspacePage(title: "Stage details", usesAtmosphere: false) {
                MilestoneDetails(milestone: displayedMilestone,
                                 node: timeline.nodes.first { $0.milestone?.id == milestone.id },
                                 count: timeline.nodes.count, submitsInApp: true,
                                 showUpcoming: milestone.id == timeline.nodes.first { $0.id == timeline.nextUpcomingStageID }?.milestone?.id)
                if openForSubmission {
                    if let prerequisite = milestone.stage.submissionPrerequisite, reviewedPrerequisite == nil {
                        Label("Available after supervisor feedback on \(prerequisite.workspaceName).", systemImage: "lock")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        submissionForm
                    }
                }

                UfuqCard {
                    Label("Submission history", systemImage: "clock.arrow.circlepath")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if historyFailed {
                        Text("Couldn’t load submission history.").foregroundStyle(.secondary)
                        Button("Try again") { Task { await loadHistory() } }
                    } else if let history {
                        if history.isEmpty {
                            Text("No submissions yet.").foregroundStyle(.secondary)
                        }
                        ForEach(history) { revision in
                            Divider()
                            revisionDetails(revision)
                        }
                    } else {
                        Text("Loading submission history…").foregroundStyle(.secondary)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(submitting) }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .interactiveDismissDisabled(submitting)
            .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.pdf]) { result in
                Task {
                    do {
                        selectedFile = try await CVFile.read(at: result.get())
                        submissionError = nil
                    } catch {
                        submissionError = error.localizedDescription
                    }
                }
            }
            .task(id: milestone.id) { await loadHistory() }
            .sheet(item: $previewRevision) { revision in
                ProposalPDFPreview(submission: revision.submission)
            }
        }
        .presentationBackground(UfuqTheme.background)
        .presentationDragIndicator(.visible)
    }

    private var evidenceTitle: String {
        switch milestone.stage {
        case .launch: "Project proposal PDF"
        case .finalOrbit: "Thesis and skills reflection PDF"
        case .landing: "Demo and viva voce PDF"
        default: evidenceRequired ? "Supporting evidence PDF" : "Supporting evidence PDF (optional)"
        }
    }

    private var submissionForm: some View {
        UfuqCard {
            if isReflection {
                Text("Your reflection").font(.headline).accessibilityAddTraits(.isHeader)
                reflectionField("Work completed", text: $completedWork)
                reflectionField("Your contribution", text: $individualContribution)
                reflectionField("Next steps", text: $nextAction)
            }
            Text(evidenceTitle).font(.headline)
            if milestone.stage == .finalOrbit {
                Text("Include the thesis and employability skills reflection in one PDF.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if milestone.stage == .landing {
                Text("Combine the exported presentation slides, poster, and viva readiness checklist in one PDF.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let selectedFile {
                Label(selectedFile.name, systemImage: "doc").font(.subheadline)
                if !evidenceRequired {
                    Button("Remove PDF") { self.selectedFile = nil }
                        .disabled(submitting)
                }
            }
            Button {
                showingPicker = true
            } label: {
                Label(selectedFile == nil ? "Choose PDF" : "Replace PDF", systemImage: "arrow.up.doc")
            }
            .buttonStyle(WorkspaceActionStyle(primary: !isReflection && selectedFile == nil))
            .disabled(submitting)
            Text("PDF up to 7 MiB").font(.caption).foregroundStyle(.secondary)
            Button(submitting ? "Submitting…" : milestone.stage.submissionAction) {
                Task { await submit() }
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(submitting || (evidenceRequired && selectedFile == nil) || (isReflection && !validReflection))
            if let submissionError {
                Text(submissionError).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            }
        }
    }

    private func reflectionField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(title, text: text, axis: .vertical)
                .accessibilityLabel(title)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
                .disabled(submitting)
        }
    }

    private var displayedMilestone: Milestone {
        var value = milestone
        if submitted { value.status = .pendingReview }
        return value
    }

    private func revisionDetails(_ revision: Revision) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Revision \(revision.submission.version)").font(.subheadline.bold())
            if let submittedAt = revision.submission.submittedAt {
                Text(submittedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if isReflection {
                ReflectionResponses(submission: revision.submission)
            }
            if let file = revision.submission.evidence.first {
                Button {
                    previewRevision = revision
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.text")
                            .foregroundStyle(UfuqTheme.action)
                        Text(file.fileName)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "eye")
                            .foregroundStyle(UfuqTheme.action)
                    }
                }
                .buttonStyle(WorkspaceActionStyle())
                .accessibilityLabel("Preview \(file.fileName)")
            }
            ForEach(revision.reviews) { review in
                VStack(alignment: .leading, spacing: 4) {
                    Text(review.decision == .approved ? "Approved" : "Changes requested")
                        .font(.subheadline.bold())
                    if !review.feedback.isEmpty { Text(review.feedback).textSelection(.enabled) }
                    ForEach(Array(review.requestedChanges.enumerated()), id: \.offset) { _, change in
                        Label(change, systemImage: "circle")
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func submit() async {
        guard !submitting, !evidenceRequired || selectedFile != nil else { return }
        var reflection: LaunchProposalService.Reflection?
        if isReflection {
            guard let reviewedPrerequisite, validReflection else { return }
            reflection = .init(launchID: reviewedPrerequisite.id, completedWork: completedWork,
                               nextAction: nextAction, individualContribution: individualContribution)
        }
        let prerequisiteID = !isReflection ? reviewedPrerequisite?.id : nil
        guard isReflection || milestone.stage.submissionPrerequisite == nil || prerequisiteID != nil else { return }
        submitting = true
        submissionError = nil
        defer { submitting = false }
        do {
            try await LaunchProposalService.submit(file: selectedFile, milestone: milestone, reflection: reflection, prerequisiteID: prerequisiteID)
            submitted = true
            selectedFile = nil
            await loadHistory()
            await onSubmitted()
        } catch {
            submissionError = error.localizedDescription
        }
    }

    private func loadHistory() async {
        historyFailed = false
        let db = Firestore.firestore()
        do {
            let snapshot = try await db.collection("progressSubmissions")
                .whereField("projectID", isEqualTo: milestone.projectID)
                .whereField("studentID", isEqualTo: milestone.studentID)
                .whereField("milestoneID", isEqualTo: milestone.id)
                .getDocuments(source: .server)
            var revisions: [Revision] = []
            for document in snapshot.documents {
                // Drafts may have incomplete fields and are not part of submission history.
                guard document.data()["submittedAt"] is Timestamp else { continue }
                let submission = try document.data(as: ProgressSubmission.self)
                guard submission.id == document.documentID else { throw FirebaseProjectService.ReadError.invalidRecord }
                let reviews = try await db.collection("submissionReviews")
                    .whereField("submissionID", isEqualTo: submission.id)
                    .getDocuments(source: .server)
                revisions.append(Revision(submission: submission, reviews: try reviews.documents
                    .map { try $0.data(as: SubmissionReview.self) }
                    .sorted { $0.createdAt < $1.createdAt }))
            }
            guard !Task.isCancelled else { return }
            history = revisions.sorted { $0.submission.version > $1.submission.version }
        } catch {
            guard !Task.isCancelled else { return }
            historyFailed = true
        }
    }
}

private struct ProposalPDFPreview: View {
    let submission: ProgressSubmission
    @Environment(\.dismiss) private var dismiss
    @State private var document: PDFDocument?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let document {
                    CVPDFView(document: document)
                } else if let errorMessage {
                    ContentUnavailableView {
                        Label("Unable to preview proposal", systemImage: "doc.text")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(.bordered)
                    }
                } else {
                    ProgressView("Loading proposal…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(UfuqTheme.background)
            .navigationTitle(submission.evidence.first?.fileName ?? "Proposal preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: submission.id) { await load() }
        }
    }

    private func load() async {
        errorMessage = nil
        do {
            let data = try await LaunchProposalService.pdf(submission)
            try Task.checkCancellation()
            guard let pdf = PDFDocument(data: data), pdf.pageCount > 0 else {
                throw LaunchProposalService.Failure("The submitted PDF could not be opened.")
            }
            document = pdf
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}


struct ReflectionResponses: View {
    let submission: ProgressSubmission

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            response("Work completed", text: submission.completedWork)
            response("Your contribution", text: submission.individualContribution)
            response("Next steps", text: submission.nextAction)
        }
    }

    private func response(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            Text(text).textSelection(.enabled)
        }
    }
}
