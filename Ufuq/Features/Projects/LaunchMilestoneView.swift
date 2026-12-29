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
    @Environment(\.showSuccess) private var showSuccess
    @State private var submitted = false
    @Environment(\.dismiss) private var dismiss
    @State private var history: [Revision]?
    @State private var historyFailed = false
    @State private var previewRevision: Revision?
    @FocusState private var focusedReflectionField: String?

    private struct Revision: Identifiable {
        let submission: ProgressSubmission
        let reviews: [SubmissionReview]
        var id: String { submission.id }
    }

    private var isReflection: Bool { milestone.stage.isBiweeklyReflection }
    private var evidenceRequired: Bool {
        !isReflection || milestone.stage == .firstContact || milestone.stage == .checkpoint
    }
    private var validReflection: Bool {
        [completedWork, nextAction, individualContribution].allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 5000
        }
    }

    var body: some View {
        NavigationStack {
            WorkspacePage(title: "Stage details") {
                StageDetailsCard(milestone: displayedMilestone, timeline: timeline, isStudent: true)
                if !submitted && timeline.canSubmit(milestone) {
                    if isReflection {
                        reflectionForm
                    } else {
                        submissionForm
                    }
                }

                submissionHistory
            }
            .background { WorkspaceBackground().ignoresSafeArea() }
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
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
        .modifier(StageSheetSizing())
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
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 22) {
                formHeading("Your submission")
                Text(evidenceTitle).font(.subheadline.weight(.semibold))
                if milestone.stage == .finalOrbit {
                    Text("Include the thesis and employability skills reflection in one PDF.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else if milestone.stage == .landing {
                    Text("Combine the exported presentation slides, poster, and viva readiness checklist in one PDF.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                evidenceUpload
            }
            submitButton
            if let submissionError {
                Text(submissionError).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            }
        }
        .padding(.bottom, UfuqTheme.contentSpacing)
    }

    private var evidenceUpload: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let selectedFile {
                Label(selectedFile.name, systemImage: "doc.text")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(UfuqTheme.contentSpacing)
                    .ufuqGlass(radius: 16)
                if !evidenceRequired {
                    Button("Remove PDF", role: .destructive) { self.selectedFile = nil }
                        .frame(minHeight: 44).disabled(submitting)
                }
            }
            Button {
                focusedReflectionField = nil
                showingPicker = true
            } label: {
                Label(selectedFile == nil ? "Choose PDF" : "Replace PDF", systemImage: "arrow.up.doc")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .ufuqGlass(radius: UfuqTheme.controlRadius, interactive: true)
            }
            .buttonStyle(.plain).disabled(submitting)
            Text("PDF up to 7 MiB").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var submitButton: some View {
        Button(submitting ? "Submitting…" : milestone.stage.submissionAction) {
            focusedReflectionField = nil
            Task { await submit() }
        }
        .buttonStyle(UfuqPrimaryButtonStyle())
        .disabled(submitting || (evidenceRequired && selectedFile == nil) || (isReflection && !validReflection))
    }

    private var reflectionForm: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 22) {
                formHeading("Your reflection")
                reflectionField("Work completed", text: $completedWork)
                reflectionField("Your contribution", text: $individualContribution)
                reflectionField("Next steps", text: $nextAction)
            }
            VStack(alignment: .leading, spacing: 22) {
                formHeading("Supporting evidence")
                Text(evidenceTitle).font(.subheadline.weight(.semibold))
                evidenceUpload
            }
            submitButton
            if let submissionError {
                Text(submissionError).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            }
        }
        .padding(.bottom, UfuqTheme.contentSpacing)
    }

    private func formHeading(_ title: String) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(UfuqTheme.action)
                .frame(width: 4, height: 26).accessibilityHidden(true)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 8)
    }

    private func reflectionField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(title, text: text, axis: .vertical)
                .accessibilityLabel(title)
                .lineLimit(3...8)
                .focused($focusedReflectionField, equals: title)
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(focusedReflectionField == title ? UfuqTheme.action : UfuqTheme.border,
                                      lineWidth: focusedReflectionField == title ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .disabled(submitting)
            if text.wrappedValue.utf8.count > 5000 {
                Text("Shorten this response to continue.").font(.caption).foregroundStyle(UfuqTheme.destructive)
            }
        }
    }

    private var displayedMilestone: Milestone {
        var value = milestone
        if submitted { value.status = .pendingReview }
        return value
    }

    @ViewBuilder
    private var submissionHistory: some View {
        if historyFailed {
            Text("Couldn’t load submissions.").foregroundStyle(.secondary)
            Button("Try again") { Task { await loadHistory() } }.frame(minHeight: 44)
        } else if let history {
            if let latest = history.first {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        Text("Revision \(latest.submission.version)").font(.subheadline.weight(.semibold))
                        if let date = latest.submission.submittedAt {
                            Divider().frame(height: 16)
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Revision \(latest.submission.version)").font(.subheadline.weight(.semibold))
                        if let date = latest.submission.submittedAt {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(UfuqTheme.contentSpacing)
                .ufuqGlass(radius: UfuqTheme.controlRadius)

                revisionDetails(latest, showsRevision: false, showsTimestamp: false, showsCards: true)

                DisclosureGroup {
                    ForEach(history) { revision in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Revision \(revision.submission.version)")
                                .font(.subheadline.weight(.semibold))
                            if let date = revision.submission.submittedAt {
                                Text(date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if revision.id != latest.id {
                                revisionDetails(revision, showsRevision: false, showsTimestamp: false)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                    }
                } label: {
                    Label("Submission history", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 32)
                }
                .tint(UfuqTheme.action)
                .padding(UfuqTheme.contentSpacing)
                .ufuqGlass(radius: UfuqTheme.controlRadius)
            } else if timeline.canSubmit(milestone) && !submitted {
                Label("No submissions yet", systemImage: "clock")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                Text(isReflection ? "Submitted reflection" : "Your submission").font(.headline)
                if isReflection {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Response heading").font(.subheadline.bold())
                            Text("Your submitted reflection response").font(.body)
                        }
                    }
                } else {
                    Label("Submitted document.pdf", systemImage: "doc.text")
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                }
            }
            .redacted(reason: .placeholder)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading submissions")
        }
    }

    private func revisionDetails(_ revision: Revision, showsRevision: Bool = true, showsTimestamp: Bool = true, showsCards: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: isReflection ? 20 : 8) {
            if showsRevision {
                Text("Revision \(revision.submission.version)").font(.subheadline.weight(.semibold))
            }
            if showsTimestamp, let submittedAt = revision.submission.submittedAt {
                Text(submittedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if isReflection {
                ReflectionResponses(submission: revision.submission, showsCards: showsCards)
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
                .font(.subheadline.weight(.medium))
                .padding(UfuqTheme.contentSpacing)
                .frame(minHeight: 52)
                .ufuqGlass(radius: 16, interactive: true)
                .buttonStyle(.plain)
                .accessibilityLabel("Preview \(file.fileName)")
            }
            ForEach(revision.reviews) { review in
                VStack(alignment: .leading, spacing: 4) {
                    Text(review.decision == .approved ? "Approved" : "Changes requested")
                        .font(.subheadline.bold())
                    if review.decision == .approved && !review.verifiedSkills.isEmpty {
                        Label(review.verifiedSkills.map(\.horizonTitle).joined(separator: ", "), systemImage: "checkmark.seal")
                            .font(.subheadline).foregroundStyle(UfuqTheme.action)
                    }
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
            guard validReflection else { return }
            reflection = .init(completedWork: completedWork,
                               nextAction: nextAction, individualContribution: individualContribution)
        }
        let prerequisiteID = timeline.submittedPrerequisite(for: milestone)?.id
        guard timeline.canSubmit(milestone) else { return }
        submitting = true
        submissionError = nil
        defer { submitting = false }
        do {
            try await LaunchProposalService.submit(file: selectedFile, milestone: milestone, reflection: reflection, prerequisiteID: prerequisiteID)
            submitted = true
            let confirmation = switch milestone.stage {
            case .launch: "Proposal submitted"
            case .finalOrbit: "Thesis and reflection submitted"
            case .landing: "Demo materials submitted"
            default: "Reflection submitted"
            }
            showSuccess(confirmation)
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

struct ProposalPDFPreview: View {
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
                    UfuqLoadingView("Loading proposal…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { WorkspaceBackground() }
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
    var showsCards = false

    var body: some View {
        if showsCards {
            VStack(spacing: 16) {
                responseCard("Work completed", text: submission.completedWork, icon: "checkmark.circle")
                responseCard("Your contribution", text: submission.individualContribution, icon: "person.2")
                responseCard("Next steps", text: submission.nextAction, icon: "flag")
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                response("Work completed", text: submission.completedWork)
                Divider()
                response("Your contribution", text: submission.individualContribution)
                Divider()
                response("Next steps", text: submission.nextAction)
            }
        }
    }

    private func responseCard(_ title: String, text: String, icon: String) -> some View {
        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 36, height: 36)
                .background(UfuqTheme.action.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                Text(text).font(.body).lineSpacing(3).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.contentSpacing)
        .ufuqGlass(radius: 16)
    }

    private func response(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text(text).font(.body).lineSpacing(3).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
