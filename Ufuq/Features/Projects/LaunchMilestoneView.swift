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
    @State private var configuredAnswers: [Int: String] = [:]
    @State private var editingExisting = false
    @State private var preparingEdit = false
    @State private var approvalChecked = false
    @State private var partnerLocked = false
    @State private var showingPicker = false
    @State private var selectedFile: CVFile?
    @State private var submitting = false
    @State private var submissionError: String?
    @Environment(\.showSuccess) private var showSuccess
    @State private var submitted = false
    @Environment(\.dynamicTypeSize) private var typeSize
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
    private var submittedPrerequisite: Milestone? {
        timeline.submittedPrerequisite(for: milestone)
    }
    private var configuredRequirements: [StageSubmissionRequirement]? {
        timeline.nodes.first { $0.milestone?.id == milestone.id }?.submissionRequirements
    }
    private var configuredResponses: [StageFieldResponse] {
        (configuredRequirements ?? []).enumerated().map { index, field in
            StageFieldResponse(title: field.title, type: field.type, text: field.type == .text ? configuredAnswers[index] ?? "" : "")
        }
    }
    private var configuredValid: Bool {
        guard let configuredRequirements else { return false }
        return StageFieldPolicy.isValid(requirements: configuredRequirements, responses: configuredResponses, hasPDF: selectedFile != nil)
    }
    private var evidenceRequired: Bool {
        if let configuredRequirements { return configuredRequirements.contains { $0.type == .pdf && !$0.optional } }
        return !isReflection || milestone.stage == .firstContact || milestone.stage == .checkpoint
    }
    private var openForSubmission: Bool {
        approvalChecked && !partnerLocked && !submitted && (editingExisting || (history?.isEmpty == true &&
            timeline.canSubmit(milestone)))
    }
    private var validReflection: Bool {
        [completedWork, nextAction, individualContribution].allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 5000
        }
    }

    var body: some View {
        NavigationStack {
            WorkspacePage(title: "Stage details") {
                stageHeader
                if milestone.stage == .launch || milestone.stage == .landing {
                    Label(milestone.stage == .launch
                          ? "Your project’s industry partner can view this proposal and record their approval."
                          : "Your project’s industry partner can view this delivery and record final sign-off.",
                          systemImage: "building.2")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
                if approvalChecked && !partnerLocked && !editingExisting,
                   displayedMilestone.status == .pendingReview || displayedMilestone.status == .changesRequested,
                   let latest = history?.first, !latest.reviews.contains(where: { $0.decision == .approved }) {
                    Button(preparingEdit ? "Loading submission…" : "Edit submission") { Task { await beginEditing() } }
                        .buttonStyle(WorkspaceActionStyle()).disabled(preparingEdit || submitting)
                }
                if partnerLocked {
                    Label("Editing is locked after industry partner approval.", systemImage: "lock")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                if editingExisting {
                    Text("Saving creates a new revision and keeps the previous submission in history.")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    Button("Cancel editing") { editingExisting = false; selectedFile = nil }
                        .disabled(submitting)
                }
                if openForSubmission {
                    if let prerequisite = milestone.stage.submissionPrerequisite, submittedPrerequisite == nil {
                        Label("Submit \(prerequisite.workspaceName) first.", systemImage: "lock")
                            .font(.subheadline)
                            .foregroundStyle(UfuqTheme.secondaryText)
                    } else if configuredRequirements != nil {
                        configuredForm
                    } else if isReflection {
                        reflectionForm
                    } else {
                        submissionForm
                    }
                }

                if !openForSubmission, let submissionError {
                    Text(submissionError).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                }
                submissionHistory
                if milestone.stage == .launch || milestone.stage == .landing,
                   let latest = history?.first {
                    PartnerDecisionReceipt(submissionID: latest.id,
                                           kind: milestone.stage == .launch ? .proposalApproval : .finalSignOff)
                }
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
            if !milestone.requiredEvidence.isEmpty {
                VStack(alignment: .leading, spacing: 22) {
                    formHeading("What to submit")
                    ForEach(milestone.requiredEvidence, id: \.self) { evidence in
                        Label(evidence, systemImage: "doc.text")
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 22) {
                formHeading("Your submission")
                Text(evidenceTitle).font(.subheadline.weight(.semibold))
                if milestone.stage == .finalOrbit {
                    Text("Include the thesis and employability skills reflection in one PDF.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                } else if milestone.stage == .landing {
                    Text("Combine the exported presentation slides, poster, and viva readiness checklist in one PDF.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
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
            Text("PDF up to 7 MiB").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private var submitButton: some View {
        Button(submitting ? "Submitting…" : editingExisting ? "Save changes" : milestone.stage.submissionAction) {
            focusedReflectionField = nil
            Task { await submit() }
        }
        .buttonStyle(UfuqPrimaryButtonStyle())
        .disabled(submitting || (evidenceRequired && selectedFile == nil) || (configuredRequirements != nil ? !configuredValid : (isReflection && !validReflection)))
    }

    private var stageHeader: some View {
        let node = timeline.nodes.first { $0.milestone?.id == milestone.id }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: UfuqTheme.contentSpacing) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(node?.title ?? milestone.stage.workspaceTitle)
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(milestone.stage.workspaceName).font(.subheadline).foregroundStyle(UfuqTheme.action)
                    CheckpointStatusLabel(
                        title: displayedMilestone.status == .approved ? "Approved by supervisor"
                            : displayedMilestone.status == .pendingReview ? "Awaiting review"
                            : displayedMilestone.stageStatusTitle(dueDate: node?.dueDate),
                        tint: displayedMilestone.isLaunchOverdue(dueDate: node?.dueDate) || displayedMilestone.status == .changesRequested
                            ? UfuqTheme.destructive
                            : (displayedMilestone.status == .approved ? UfuqTheme.success : UfuqTheme.action)
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let node, !typeSize.isAccessibilitySize {
                    JourneyPlanetArtwork(asset: node.planetAsset, phase: Double(node.index), showsOrbit: true)
                        .frame(width: 88, height: 88)
                }
            }
            if let due = milestone.dueAt ?? node?.dueDate {
                Label("Due \(due.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
            if openForSubmission && !milestone.instructions.isEmpty {
                Text(milestone.instructions.replacingOccurrences(of: " in Moodle.", with: " in Ufuq."))
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText).textSelection(.enabled)
            }
        }
        .padding(.bottom, UfuqTheme.contentSpacing)
    }

    private var configuredForm: some View {
        VStack(alignment: .leading, spacing: 28) {
            formHeading("Your submission")
            ForEach(Array((configuredRequirements ?? []).enumerated()), id: \.offset) { index, field in
                if field.type == .text {
                    reflectionField(field.title + (field.optional ? " (optional)" : ""),
                                    text: Binding(get: { configuredAnswers[index] ?? "" }, set: { configuredAnswers[index] = $0 }))
                }
            }
            if let fields = configuredRequirements, fields.contains(where: { $0.type == .pdf }) {
                UfuqGlassCard {
                    ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                        if field.type == .pdf {
                            Label(field.title + (field.optional ? " · Optional" : " · Required"), systemImage: "doc.text")
                                .font(.subheadline)
                        }
                    }
                    Text("Combine the document requirements in one PDF.")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    evidenceUpload
                }
            }
            submitButton
            if let submissionError { Text(submissionError).foregroundStyle(UfuqTheme.destructive) }
        }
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
                if !milestone.requiredEvidence.isEmpty {
                    ForEach(milestone.requiredEvidence, id: \.self) { evidence in
                        Label(evidence, systemImage: "doc.text")
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    }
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
            Text("Couldn’t load submissions.").foregroundStyle(UfuqTheme.secondaryText)
            Button("Try again") { Task { await loadHistory() } }.frame(minHeight: 44)
        } else if let history {
            if let latest = history.first {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        Text("Revision \(latest.submission.version)").font(.subheadline.weight(.semibold))
                        if let date = latest.submission.submittedAt {
                            Divider().frame(height: 16)
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Revision \(latest.submission.version)").font(.subheadline.weight(.semibold))
                        if let date = latest.submission.submittedAt {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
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
                                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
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
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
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
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            }
            if isReflection || revision.submission.fieldResponses != nil {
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
                    if review.decision != .approved {
                        Text("Changes requested").font(.subheadline.bold())
                    }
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

    private func beginEditing() async {
        guard !preparingEdit, !submitting else { return }
        preparingEdit = true; submissionError = nil
        defer { preparingEdit = false }
        do {
            let db = Firestore.firestore()
            let current = try await db.collection("milestones").document(milestone.id).getDocument(source: .server)
            guard ["pendingReview", "changesRequested"].contains(current.get("status") as? String ?? ""),
                  let sid = current.get("currentSubmissionID") as? String else {
                throw LaunchProposalService.Failure("This submission is no longer open for editing.")
            }
            guard try await PartnerProjectApprovalService.decision(submissionID: sid) == nil else {
                partnerLocked = true
                throw LaunchProposalService.Failure("Editing is locked after industry partner approval.")
            }
            let existing = try await db.collection("progressSubmissions").document(sid)
                .getDocument(source: .server).data(as: ProgressSubmission.self)
            var file: CVFile?
            if let evidence = existing.evidence.first {
                let data = try await LaunchProposalService.pdf(existing)
                file = try CVFile.validate(data: data, name: evidence.fileName)
            }
            try Task.checkCancellation()
            completedWork = existing.completedWork
            individualContribution = existing.individualContribution
            nextAction = existing.nextAction
            configuredAnswers = Dictionary(uniqueKeysWithValues: (existing.fieldResponses ?? []).enumerated().map { ($0.offset, $0.element.text) })
            selectedFile = file
            submitted = false
            editingExisting = true
        } catch { if !Task.isCancelled { submissionError = error.localizedDescription } }
    }

    private func submit() async {
        guard !submitting, !evidenceRequired || selectedFile != nil else { return }
        var reflection: LaunchProposalService.Reflection?
        if isReflection {
            guard configuredRequirements != nil ? configuredValid : validReflection else { return }
            reflection = .init(completedWork: completedWork,
                               nextAction: nextAction, individualContribution: individualContribution)
        }
        let prerequisiteID = timeline.submittedPrerequisite(for: milestone)?.id
        guard editingExisting || timeline.canSubmit(milestone) else { return }
        submitting = true
        submissionError = nil
        defer { submitting = false }
        do {
            if configuredRequirements != nil, !configuredValid { return }
            try await LaunchProposalService.submit(file: selectedFile, milestone: milestone, reflection: reflection,
                                                   prerequisiteID: prerequisiteID,
                                                   fieldResponses: configuredRequirements == nil ? nil : configuredResponses)
            submitted = true
            let confirmation = switch milestone.stage {
            case .launch: "Proposal submitted"
            case .finalOrbit: "Thesis and reflection submitted"
            case .landing: "Demo materials submitted"
            default: "Reflection submitted"
            }
            showSuccess(confirmation)

            editingExisting = false
            selectedFile = nil
            await loadHistory()
            await onSubmitted()
        } catch {
            submissionError = error.localizedDescription
        }
    }

    private func loadHistory() async {
        historyFailed = false
        approvalChecked = false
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
            partnerLocked = false
            if let latest = history?.first,
               milestone.stage == .launch || milestone.stage == .landing {
                partnerLocked = try await PartnerProjectApprovalService.decision(submissionID: latest.id) != nil
            }
            approvalChecked = true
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
        if let fields = submission.fieldResponses {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                    if field.type == .text {
                        responseCard(field.title, text: field.text.isEmpty ? "Not provided" : field.text, icon: "text.alignleft")
                    }
                }
            }
        } else if showsCards {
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
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.secondaryText)
            Text(text).font(.body).lineSpacing(3).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
