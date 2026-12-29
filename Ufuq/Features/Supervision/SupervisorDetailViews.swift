//
//  SupervisorDetailViews.swift
//  Ufuq
//
//  Created by Widad Mohamed on 05/12/2026.
//

import PDFKit
import SwiftUI
import UfuqModels

// MARK: - Shared Moodle Submission Detail View

struct SupervisorMoodleSubmissionView: View {
    let item: SupervisorMoodleItem
    let isDemo: Bool
    private let previewFeedbackOverride: SupervisorReviewFeedbackState?
    private let previewInitialDecision: ReviewDecision
    private let previewInitialFeedback: String
    private let previewInitialRequestedChanges: [String]
    private let previewInitialSelectedSkills: [SkillCluster]
    private let previewInitialValidationError: SupervisorReviewValidationError?

    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedSubmissionID: String?
    @State private var feedbackState: SupervisorReviewFeedbackState = .noSubmission
    @State private var feedbackRequestID = UUID()
    @State private var feedbackReloadToken = 0
    @State private var completedDecision: ReviewDecision?
    @State private var confirmationDecision: ReviewDecision?
    @State private var showingPDFSheet = false
    @State private var pdfSheetTitle = "Submitted PDF"
    @State private var loadedPDFDocument: PDFDocument?
    @State private var isLoadingPDF = false
    @State private var pdfErrorMessage: String?

    init(
        item: SupervisorMoodleItem,
        isDemo: Bool,
        previewFeedbackOverride: SupervisorReviewFeedbackState? = nil,
        initialSelectedSubmissionID: String? = nil,
        previewInitialDecision: ReviewDecision = .approved,
        previewInitialFeedback: String = "",
        previewInitialRequestedChanges: [String] = [],
        previewInitialSelectedSkills: [SkillCluster] = [],
        previewInitialValidationError: SupervisorReviewValidationError? = nil
    ) {
        self.item = item
        self.isDemo = isDemo
        self.previewFeedbackOverride = previewFeedbackOverride
        self.previewInitialDecision = previewInitialDecision
        self.previewInitialFeedback = previewInitialFeedback
        self.previewInitialRequestedChanges = previewInitialRequestedChanges
        self.previewInitialSelectedSkills = previewInitialSelectedSkills
        self.previewInitialValidationError = previewInitialValidationError
        self._selectedSubmissionID = State(
            initialValue: initialSelectedSubmissionID ?? item.revisions.first?.id ?? item.submission?.id
        )
    }

    private var statusColor: Color {
        SupervisionToneStyle.color(for: item.statusTone, colorScheme: colorScheme)
    }

    private var activeSubmission: ProgressSubmissionSummary? {
        if let selectedSubmissionID,
           let matched = item.revisions.first(where: { $0.id == selectedSubmissionID }) {
            return matched
        }
        return item.revisions.first ?? item.submission
    }

    private var isViewingLatestRevision: Bool {
        guard let activeID = activeSubmission?.id,
              let latestID = (item.revisions.first ?? item.submission)?.id else {
            return false
        }
        return activeID == latestID
    }

    /// Only the latest submitted revision of a `pendingReview` milestone is eligible for review decisions.
    private var isEligibleForReviewDecision: Bool {
        completedDecision == nil
            && item.milestoneStatus == .pendingReview
            && activeSubmission != nil
            && isViewingLatestRevision
    }

    private var effectiveStatusLabel: String {
        switch completedDecision {
        case .approved:
            return "Approved"
        case .changesRequested:
            return "Changes requested"
        case nil:
            return item.statusLabel
        }
    }

    private var effectiveStatusColor: Color {
        switch completedDecision {
        case .approved:
            return SupervisionToneStyle.color(for: .approved, colorScheme: colorScheme)
        case .changesRequested:
            return SupervisionToneStyle.color(for: .revision, colorScheme: colorScheme)
        case nil:
            return statusColor
        }
    }

    private var isViewingHistoricalRevision: Bool {
        activeSubmission != nil && item.revisions.count > 1 && !isViewingLatestRevision
    }

    private var feedbackTaskKey: String {
        "\(item.projectID)#\(item.milestoneID ?? "none")#\(activeSubmission?.id ?? "none")-\(isDemo)-\(feedbackReloadToken)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                headerCard
                if !isDemo, !isViewingHistoricalRevision, let milestoneID = item.milestoneID {
                    PartnerMilestoneDecisionStatus(milestoneID: milestoneID)
                }
                if let url = item.moodleURL {
                    Link("Open Moodle", destination: url)
                }

                if let submission = activeSubmission {
                    progressUpdateSection(submission)
                    submittedEvidenceSection(submission)
                } else {
                    emptySubmissionCard
                }

                if item.revisions.count > 1 {
                    previousRevisionsSection
                }

                supervisorFeedbackSection

                reviewDecisionSection
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing * 3)
            .foregroundStyle(UfuqTheme.ink)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Submission details")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: feedbackTaskKey) {
            await loadFeedbackForActiveSubmission()
        }
        .sheet(isPresented: $showingPDFSheet) {
            submittedPDFPreviewSheet
        }
        .overlay {
            if let confirmationDecision {
                SupervisorReviewConfirmationOverlay(decision: confirmationDecision) {
                    self.confirmationDecision = nil
                }
            }
        }
    }

    // MARK: - Header & Moodle Action

    private var headerCard: some View {
        let secondaryInk = SupervisionTextStyle.secondaryInk(for: colorScheme)
        return UfuqGlassCard {
            Text(item.studentLabel)
                .font(.title2.bold())
                .fixedSize(horizontal: false, vertical: true)

            Text("\(item.projectTitle) · \(item.stageName)")
                .font(.callout)
                .foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            SupervisionStatusBadge(text: effectiveStatusLabel, color: effectiveStatusColor)

            if let dueAt = item.dueAt {
                Text("\(item.milestoneTitle) · Due \(dueAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(item.milestoneTitle)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(item.statusHeadline)
                .font(.subheadline)
                .foregroundStyle(secondaryInk)
        }
    }

    // MARK: - Structured Progress Update

    private func progressUpdateSection(_ submission: ProgressSubmissionSummary) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Progress update")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqGlassCard {
                HStack(alignment: .firstTextBaseline, spacing: UfuqTheme.compactSpacing) {
                    Text("Revision v\(submission.version)")
                        .font(.headline)

                    Spacer(minLength: 0)

                    Text("Submitted \(submission.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.subheadline)
                        .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                }

                if let fields = submission.fieldResponses {
                    ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                        if field.type == .text {
                            labeledSubmissionBlock(title: field.title, body: field.text.isEmpty ? "Not provided" : field.text)
                        }
                    }
                } else if !submission.completedWork.isEmpty {
                    labeledSubmissionBlock(title: "Completed work", body: submission.completedWork)
                }

                if !submission.individualContribution.isEmpty {
                    labeledSubmissionBlock(title: "Individual contribution", body: submission.individualContribution)
                }

                if !submission.nextAction.isEmpty {
                    labeledSubmissionBlock(title: "Next tasks", body: submission.nextAction)
                }

                if submission.skillCluster != nil || !(submission.skillReflection ?? "").isEmpty {
                    Divider()

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Skill reflection")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        if let cluster = submission.skillCluster {
                            Text(cluster.displayName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                        }

                        if let reflection = submission.skillReflection, !reflection.isEmpty {
                            Text(reflection)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func labeledSubmissionBlock(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(body)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var emptySubmissionCard: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Progress update")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqGlassCard {
                Text("No submitted revision yet")
                    .font(.subheadline.weight(.semibold))

                Text("The student has not submitted work for this milestone yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Submitted Evidence

    private func submittedEvidenceSection(_ submission: ProgressSubmissionSummary) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Evidence")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqGlassCard {
                if submission.evidenceFiles.isEmpty && submission.imageCount == 0 {
                    Text("No evidence files or images attached to revision v\(submission.version).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    if !submission.evidenceFiles.isEmpty {
                        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                            ForEach(Array(submission.evidenceFiles.enumerated()), id: \.element.id) { index, file in
                                if index > 0 {
                                    Divider()
                                }
                                SupervisorEvidenceFileRow(file: file, fallbackDate: submission.submittedAt)
                            }
                        }
                    }

                    if submission.imageCount > 0 {
                        if !submission.evidenceFiles.isEmpty {
                            Divider()
                        }
                        Label(
                            submission.imageCount == 1
                                ? "1 attached image"
                                : "\(submission.imageCount) attached images",
                            systemImage: "photo.on.rectangle"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    if !isDemo,
                       item.milestoneID != nil,
                       submission.evidenceFiles.contains(where: { $0.shortFileTypeLabel == "PDF" }) {
                        Divider()
                        Button {
                            showingPDFSheet = true
                            Task { await loadSubmittedPDF(for: submission) }
                        } label: {
                            Label("Preview submitted PDF", systemImage: "doc.richtext")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Previous Revisions

    private var previousRevisionsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Submitted revisions")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqGlassCard {
                ForEach(Array(item.revisions.enumerated()), id: \.element.id) { index, revision in
                    if index > 0 {
                        Divider()
                    }
                    let isSelected = revision.id == activeSubmission?.id
                    Button {
                        guard !isSelected else { return }
                        selectedSubmissionID = revision.id
                    } label: {
                        HStack(spacing: UfuqTheme.contentSpacing) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(index == 0 ? "Revision v\(revision.version) · Latest" : "Revision v\(revision.version)")
                                    .font(.subheadline.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? UfuqTheme.action : UfuqTheme.ink)

                                Text("Submitted \(revision.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 0)

                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.body)
                                .foregroundStyle(isSelected ? UfuqTheme.action : .secondary)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isSelected ? "Selected" : "Not selected")
                }
            }
        }
    }

    // MARK: - Supervisor Feedback

    private var supervisorFeedbackSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Supervisor feedback")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqGlassCard {
                SupervisorFeedbackHistoryContent(
                    feedbackState: feedbackState,
                    onRetry: {
                        feedbackReloadToken += 1
                    }
                )
            }
        }
    }

    // MARK: - Review Decision Section

    @ViewBuilder
    private var reviewDecisionSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Review decision")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            if isEligibleForReviewDecision, let submission = activeSubmission {
                SupervisorReviewDecisionCard(
                    submissionVersion: submission.version,
                    initialDecision: previewInitialDecision,
                    initialFeedback: previewInitialFeedback,
                    initialRequestedChanges: previewInitialRequestedChanges,
                    initialSelectedSkills: previewInitialSelectedSkills,
                    initialValidationError: previewInitialValidationError,
                    onSubmit: isDemo ? nil : { draft in
                        try await submitLiveReviewDecision(draft, for: submission)
                    }
                )
                .id(submission.id)
            } else if let completedDecision {
                UfuqGlassCard {
                    Label(
                        completedDecision == .approved ? "Milestone approved" : "Changes requested",
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(effectiveStatusColor)

                    Text("Your review decision has been recorded and the student has been notified.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if isViewingHistoricalRevision, let submission = activeSubmission {
                UfuqGlassCard {
                    Text("Historical revision v\(submission.version) (read-only)")
                        .font(.subheadline.weight(.semibold))

                    Text("Review decisions can only be submitted on the latest pending revision.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                UfuqGlassCard {
                    Text("Review decision unavailable")
                        .font(.subheadline.weight(.semibold))

                    Text(
                        activeSubmission == nil
                            ? "A submitted progress update is required before submitting a review decision."
                            : "Review decisions are only available for milestones awaiting review."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Live Review Submission & PDF Preview

    @MainActor
    private func submitLiveReviewDecision(
        _ draft: SupervisorReviewDecisionDraft,
        for submission: ProgressSubmissionSummary
    ) async throws {
        guard let milestoneID = item.milestoneID, !milestoneID.isEmpty else {
            throw LaunchProposalService.Failure("This submission is missing its milestone identifier.")
        }
        try await LaunchProposalService.review(
            submissionID: submission.id,
            milestoneID: milestoneID,
            projectID: item.projectID,
            studentID: item.studentID,
            decision: draft.decision,
            feedback: draft.feedback,
            requestedChanges: draft.requestedChanges,
            verifiedSkills: draft.verifiedSkills
        )
        completedDecision = draft.decision
        confirmationDecision = draft.decision
        feedbackReloadToken += 1
        SupervisorRefreshCenter.shared.notifyDataDidChange()
    }

    @MainActor
    private func loadSubmittedPDF(for submission: ProgressSubmissionSummary) async {
        pdfSheetTitle = "Revision v\(submission.version) PDF"
        isLoadingPDF = true
        pdfErrorMessage = nil
        loadedPDFDocument = nil
        defer { isLoadingPDF = false }

        do {
            let selectedRecord = try await LaunchProposalService.submission(id: submission.id)
            guard selectedRecord.id == submission.id else {
                throw LaunchProposalService.Failure("The selected submission could not be verified.")
            }
            let data = try await LaunchProposalService.pdf(selectedRecord)
            guard let document = PDFDocument(data: data), document.pageCount > 0 else {
                throw LaunchProposalService.Failure("The submitted PDF could not be opened.")
            }
            loadedPDFDocument = document
        } catch {
            pdfErrorMessage = error.localizedDescription
        }
    }

    private var submittedPDFPreviewSheet: some View {
        NavigationStack {
            Group {
                if isLoadingPDF {
                    VStack(spacing: UfuqTheme.contentSpacing) {
                        ProgressView()
                        Text("Loading submitted PDF…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let loadedPDFDocument {
                    CVPDFView(document: loadedPDFDocument)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView(
                        "PDF Unavailable",
                        systemImage: "doc.text",
                        description: Text(pdfErrorMessage ?? "The submitted PDF could not be loaded.")
                    )
                }
            }
            .background { WorkspaceBackground().ignoresSafeArea() }
            .navigationTitle(pdfSheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingPDFSheet = false }
                }
            }
        }
    }

    // MARK: - Feedback Loading

    @MainActor
    private func loadFeedbackForActiveSubmission() async {
        let request = UUID()
        feedbackRequestID = request

        #if DEBUG
        if let previewFeedbackOverride {
            feedbackState = previewFeedbackOverride
            return
        }
        if isDemo {
            guard let submissionID = activeSubmission?.id, !submissionID.isEmpty else {
                feedbackState = .noSubmission
                return
            }
            feedbackState = .loaded(item.previewFeedbackBySubmissionID[submissionID] ?? [])
            return
        }
        #endif

        guard let submissionID = activeSubmission?.id, !submissionID.isEmpty else {
            feedbackState = .noSubmission
            return
        }

        // Clear any prior revision's feedback immediately while loading the newly selected revision.
        feedbackState = .loading

        let result = await SupervisorDashboardService().fetchSubmissionReviews(
            submissionID: submissionID,
            projectID: item.projectID,
            milestoneID: item.milestoneID
        )
        guard !Task.isCancelled, feedbackRequestID == request else { return }
        feedbackState = result
    }
}

// MARK: - Read-Only Student Progress Detail View

struct SupervisorStudentProgressView: View {
    let student: AssignedStudentRecord
    let isDemo: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(AuthenticatedSession.self) private var session

    @State private var feedbackState: SupervisorReviewFeedbackState = .noSubmission
    @State private var requestState: SupervisorProgressUpdateRequestState
    @State private var showingNotifiedOverlay = false
    @State private var feedbackReloadToken = 0
    @State private var expanded = false
    @State private var showingSubmission = false
    @State private var timeline: JourneyTimeline?
    @State private var loadedProject: Project?
    @State private var isLoadingJourney = false
    @State private var journeyErrorMessage: String?
    @State private var journeyReloadToken = 0
    @State private var selectedJourneyMilestone: Milestone?
    @State private var liveCheckIn: SupervisorCheckInInfo?
    @State private var isLoadingCheckIn = false
    @State private var checkInErrorMessage: String?
    @State private var checkInReloadToken = 0
    @State private var studentBlockers: [ProjectBlocker] = []
    @State private var isLoadingBlockers = false
    @State private var blockersErrorMessage: String?
    @State private var blockersReloadToken = 0
    @State private var projectSupervisorIDs: Set<String> = []
    @State private var selectedBlockerForDetail: ProjectBlocker?
    @State private var showingEscalateSheet = false
    @State private var showingEscalatedConfirmation = false
    private let hasInitialRequestStateOverride: Bool
    private let hasInitialTimelineOverride: Bool

    init(
        student: AssignedStudentRecord,
        isDemo: Bool,
        initialRequestState: SupervisorProgressUpdateRequestState = .idle,
        initialTimeline: JourneyTimeline? = nil,
        initialExpanded: Bool = false
    ) {
        self.student = student
        self.isDemo = isDemo
        self._requestState = State(initialValue: initialRequestState)
        self._timeline = State(initialValue: initialTimeline)
        self._expanded = State(initialValue: initialExpanded)
        self.hasInitialRequestStateOverride = initialRequestState != .idle
        self.hasInitialTimelineOverride = initialTimeline != nil
    }

    private var statusColor: Color {
        SupervisionToneStyle.color(for: student.statusTone, colorScheme: colorScheme)
    }

    private var latestFeedback: SubmissionReviewSummary? {
        if case .loaded(let reviews) = feedbackState {
            return reviews.first
        }
        return nil
    }

    private var displayedCheckIn: SupervisorCheckInInfo? {
        #if DEBUG
        if isDemo {
            return .previewSample
        }
        #endif
        return liveCheckIn
    }

    private var checkInTaskKey: String {
        "\(student.projectID)#\(student.studentID)-\(session.account?.id ?? "none")-\(isDemo)-\(checkInReloadToken)"
    }

    private var blockersTaskKey: String {
        "\(student.projectID)#\(student.studentID)-\(session.account?.id ?? "none")-\(isDemo)-\(blockersReloadToken)"
    }

    private var journeyTaskKey: String {
        "\(student.projectID)#\(student.studentID)-\(session.account?.id ?? "none")-\(session.role?.rawValue ?? "none")-\(isDemo)-\(journeyReloadToken)"
    }

    private var hasExistingSupervisorEscalation: Bool {
        let targetID = student.currentMilestoneID.map { "sup_\($0)" } ?? "sup_\(student.studentID)"
        return studentBlockers.contains { $0.id == targetID || ($0.isSupervisorInitiated && $0.status == .open && $0.milestoneID == student.currentMilestoneID) }
    }

    private var feedbackTaskKey: String {
        "\(student.projectID)#\(student.currentMilestoneID ?? "none")#\(student.latestSubmission?.id ?? "none")-\(isDemo)-\(feedbackReloadToken)"
    }

    private var milestoneCountLabel: String {
        "\(student.approvedMilestonesCount) of \(student.applicableMilestonesCount)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                SupervisorProgressSummaryCard(
                    student: student,
                    statusColor: statusColor,
                    latestFeedback: latestFeedback,
                    timeline: timeline
                )

                if !student.currentInstructions.isEmpty {
                    CheckpointProgressSection(title: "What to do") {
                        Text(student.currentInstructions).font(.subheadline)
                    }
                }
                if let url = student.moodleURL {
                    Link("Open Moodle", destination: url)
                }
                requestProgressUpdateSection

                evidenceSection

                approvedMilestonesSection

                blockersAndEscalationsSection

                workspaceToolsSection

                nextCheckInSection
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing * 2)
            .foregroundStyle(UfuqTheme.ink)
        }
        .foregroundStyle(UfuqTheme.ink)
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Student Progress")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: feedbackTaskKey) {
            await loadFeedback()
        }
        .task(id: requestHistoryTaskKey) {
            await loadProgressUpdateRequestState()
        }
        .task(id: checkInTaskKey) {
            await loadNextCheckIn()
        }
        .task(id: blockersTaskKey) {
            await loadStudentBlockers()
        }
        .task(id: journeyTaskKey) {
            await loadJourneyTimeline()
        }
        .sheet(item: $selectedJourneyMilestone) { milestone in
            if let timeline, let loadedProject {
                WorkspaceMilestonesPreview(
                    project: loadedProject,
                    milestones: [milestone],
                    timeline: timeline,
                    isStudentStage: false
                )
            }
        }
        .sheet(item: $selectedBlockerForDetail, onDismiss: { blockersReloadToken += 1 }) { report in
            ProjectBlockersView(projectID: student.projectID, initialReportID: report.id)
        }
        .sheet(isPresented: $showingEscalateSheet) {
            SupervisorEscalateConcernSheet(
                studentName: student.studentLabel,
                projectID: student.projectID,
                projectTitle: student.projectTitle,
                studentID: student.studentID,
                supervisorID: session.account?.id ?? "",
                milestoneID: student.currentMilestoneID,
                milestoneTitle: student.currentMilestoneTitle
            ) {
                showingEscalateSheet = false
                blockersReloadToken += 1
                showingEscalatedConfirmation = true
                SupervisorRefreshCenter.shared.notifyDataDidChange()
            }
        }
        .overlay {
            if showingNotifiedOverlay {
                SupervisorProgressUpdateNotifiedOverlay(
                    studentName: student.studentLabel,
                    projectTitle: student.projectTitle
                ) {
                    showingNotifiedOverlay = false
                }
            } else if showingEscalatedConfirmation {
                SupervisorConfirmationAlertOverlay(
                    title: "Escalated to coordinator",
                    message: "Your escalation for \(student.studentLabel) has been sent to the cohort coordinator for review."
                ) {
                    showingEscalatedConfirmation = false
                }
            }
        }
    }

    private var requestHistoryTaskKey: String {
        "\(student.projectID)#\(student.currentMilestoneID ?? "none")-\(session.account?.id ?? "none")-\(isDemo)"
    }

    private var requestProgressUpdateSection: some View {
        SupervisorProgressUpdateRequestSection(state: requestState) {
            Task { await sendProgressUpdateRequest() }
        }
    }

    @MainActor
    private func loadProgressUpdateRequestState() async {
        guard !isDemo, !hasInitialRequestStateOverride else { return }

        guard let milestoneID = student.currentMilestoneID, !milestoneID.isEmpty else {
            requestState = .ineligible("No open milestone is assigned to request a progress update.")
            return
        }

        if let status = student.currentMilestoneStatus {
            switch status {
            case .pendingReview:
                requestState = .ineligible("This student already submitted an update awaiting your review.")
                return
            case .approved, .notApplicable:
                requestState = .ineligible("Progress update requests are only available for open milestones.")
                return
            case .inProgress, .upcoming, .changesRequested:
                break
            }
        }

        guard session.role == .supervisor, session.account != nil else {
            requestState = .ineligible("Sign in with an authorized academic supervisor account to send reminders.")
            return
        }

        requestState = .loadingHistory
        do {
            let existing = try await SupervisorProgressUpdateRequestService().fetchRequest(
                projectID: student.projectID,
                milestoneID: milestoneID
            )
            guard !Task.isCancelled else { return }
            applyRequestRecord(existing)
        } catch {
            guard !Task.isCancelled else { return }
            // Do not block sending on a transient history read failure; the server transaction still enforces cooldown and cap.
            requestState = .idle
        }
    }

    @MainActor
    private func sendProgressUpdateRequest() async {
        if isDemo {
            requestState = (requestState == .unavailable) ? .idle : .unavailable
            return
        }
        guard !requestState.isActionDisabled else { return }

        guard let milestoneID = student.currentMilestoneID, !milestoneID.isEmpty else {
            requestState = .ineligible("No open milestone is assigned to request a progress update.")
            return
        }
        guard let supervisorUID = session.account?.id, session.role == .supervisor else {
            requestState = .failed("Sign in with an authorized academic supervisor account to send a progress update request.")
            return
        }

        requestState = .sending
        do {
            let record = try await SupervisorProgressUpdateRequestService().sendRequest(
                projectID: student.projectID,
                projectTitle: student.projectTitle,
                milestoneID: milestoneID,
                studentID: student.studentID,
                supervisorUID: supervisorUID
            )
            guard !Task.isCancelled else { return }
            applyRequestRecord(record)
            showingNotifiedOverlay = true
            SupervisorRefreshCenter.shared.notifyDataDidChange()
        } catch {
            guard !Task.isCancelled else { return }
            requestState = .failed(error.localizedDescription)
        }
    }

    private func applyRequestRecord(_ record: SupervisorProgressUpdateRequestRecord?) {
        guard let record else {
            requestState = .idle
            return
        }
        if record.hasReachedLimit {
            requestState = .limitReached(
                lastRequestedAt: record.lastRequestedAt,
                requestCount: record.requestCount
            )
        } else if record.isCoolingDown() {
            requestState = .cooldown(
                lastRequestedAt: record.lastRequestedAt,
                nextAvailableAt: record.nextAvailableAt,
                requestCount: record.requestCount
            )
        } else {
            requestState = .idle
        }
    }

    private var evidenceSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Evidence")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            SupervisorProgressEvidenceCard(
                student: student,
                feedbackState: feedbackState,
                isDemo: isDemo,
                onRetryFeedback: {
                    feedbackReloadToken += 1
                }
            )
        }
    }

    private var approvedMilestonesSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Approved Journey stages")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            SupervisorApprovedMilestonesCard(milestones: student.approvedMilestones, timeline: timeline)
        }
    }

    private var workspaceToolsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Project workspace")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            journeyRowSection
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .ufuqGlass()

            if expanded, let timeline, !timeline.nodes.isEmpty {
                if timeline.templateUnavailable {
                    Text("Showing assigned stages only.")
                        .font(.subheadline)
                        .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                        .padding(.horizontal, 4)
                }
                GlassEffectContainer(spacing: 0) {
                    JourneyStageTimeline(
                        timeline: timeline,
                        showsApprovalDate: true,
                        showsPartnerDecision: !isDemo
                    ) { milestone in
                        selectedJourneyMilestone = milestone
                    }
                }
            }

            if !isDemo {
                WorkspaceQuickActions {
                    ProjectDiscussionCard(projectID: student.projectID, studentID: student.studentID, tile: true)
                    NavigationLink { ProjectFilesView(projectID: student.projectID) } label: {
                        WorkspaceActionTile(title: "Shared files", icon: "folder", tint: UfuqTheme.action)
                    }
                    NavigationLink { ProjectBlockersView(projectID: student.projectID, studentID: student.studentID) } label: {
                        WorkspaceActionTile(title: "Project blockers", icon: "flag", tint: UfuqTheme.destructive)
                    }
                    NavigationLink { ReviewsView(isDemo: isDemo) } label: {
                        WorkspaceActionTile(title: "Submission reviews", icon: "doc.text.magnifyingglass", tint: UfuqTheme.gold)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var journeyRowSection: some View {
        if isLoadingJourney && timeline == nil {
            UfuqLoadingView("Loading Journey…")
                .frame(maxWidth: .infinity, minHeight: 68)
        } else if let journeyErrorMessage, timeline == nil {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                ProjectProgressRow(
                    title: "Journey",
                    subtitle: "\(milestoneCountLabel) approved",
                    icon: "list.bullet",
                    tint: UfuqTheme.action,
                    chevron: nil
                )
                Text(journeyErrorMessage)
                    .font(.subheadline)
                    .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                    .padding(.leading, ProjectProgressRow.textInset)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") {
                    journeyReloadToken += 1
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .frame(minHeight: 44, alignment: .leading)
                .padding(.leading, ProjectProgressRow.textInset)
                .padding(.bottom, 8)
            }
        } else if let timeline {
            if timeline.nodes.isEmpty {
                ProjectProgressRow(
                    title: "Journey",
                    subtitle: "No stages assigned yet",
                    icon: "list.bullet",
                    tint: UfuqTheme.action,
                    chevron: nil
                )
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
                } label: {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        journeyHeader(timeline: timeline, at: context.date)
                    }
                }
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityHint(expanded ? "Collapses the student's Journey stages" : "Expands the student's Journey stages")
            }
        } else {
            ProjectProgressRow(
                title: "Journey",
                subtitle: "\(milestoneCountLabel) approved",
                icon: "list.bullet",
                tint: UfuqTheme.action,
                chevron: nil
            )
        }
    }

    private func journeyHeader(timeline: JourneyTimeline, at date: Date) -> some View {
        let overdue = (timeline.urgentCheckpoint(at: date)?.days ?? 0) < 0
        let tint = overdue ? UfuqTheme.destructive : UfuqTheme.gold
        let secondaryInk = SupervisionTextStyle.secondaryInk(for: colorScheme)

        return VStack(alignment: .leading, spacing: 0) {
            ProjectProgressRow(
                title: "Journey",
                subtitle: "\(timeline.approvedCount) of \(timeline.applicableCount) approved",
                icon: "list.bullet",
                tint: UfuqTheme.action,
                chevron: expanded ? "chevron.up" : "chevron.down"
            )
            VStack(alignment: .leading, spacing: 8) {
                JourneyProgressSegments(timeline: timeline, tint: tint)
                if let current = timeline.current {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle()
                            .fill(tint)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(timeline.title(for: current.stage) ?? current.stage.workspaceTitle)
                            .foregroundStyle(UfuqTheme.ink)
                        Text("· \(overdue ? "Overdue" : current.status.workspaceTitle)")
                            .bold()
                            .foregroundStyle(overdue ? UfuqTheme.destructive : UfuqTheme.action)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(
                        timeline.hasUnassignedStages
                            ? "Awaiting assignment"
                            : timeline.progress == nil
                                ? "No applicable stages"
                                : "All applicable stages approved"
                    )
                    .foregroundStyle(secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.subheadline)
            .padding(.leading, ProjectProgressRow.textInset)
            .padding(.bottom, 16)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }

    @MainActor
    private func loadJourneyTimeline() async {
        guard !hasInitialTimelineOverride else { return }
        if isDemo {
            #if DEBUG
            timeline = .previewSupervisorSample
            #endif
            return
        }
        guard let uid = session.account?.id, session.role == .supervisor else {
            journeyErrorMessage = "Sign in as an assigned academic supervisor to view this student's Journey."
            return
        }

        isLoadingJourney = true
        journeyErrorMessage = nil
        defer { isLoadingJourney = false }

        do {
            let project = try await FirebaseProjectMessagingService().project(id: student.projectID)
            let result = try await FirebaseProjectService().journey(
                project: project,
                uid: uid,
                role: .supervisor,
                studentID: student.studentID
            )
            guard !Task.isCancelled, session.account?.id == uid else { return }
            loadedProject = project
            timeline = result
        } catch {
            guard !Task.isCancelled else { return }
            journeyErrorMessage = "Couldn’t load Journey."
        }
    }

    private var blockersAndEscalationsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack {
                Text("Blockers & escalations")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !isDemo && session.role == .supervisor {
                    Button {
                        showingEscalateSheet = true
                    } label: {
                        Label("Escalate concern", systemImage: "exclamationmark.bubble")
                            .font(.caption.weight(.semibold))
                    }
                    .disabled(hasExistingSupervisorEscalation)
                    .foregroundStyle(hasExistingSupervisorEscalation ? .secondary : UfuqTheme.action)
                    .frame(minHeight: 44)
                }
            }

            if isDemo {
                UfuqGlassCard {
                    Text("Live blockers and coordinator escalations appear here when signed in.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if isLoadingBlockers && studentBlockers.isEmpty {
                UfuqGlassCard {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        ProgressView()
                        Text("Loading student blockers…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let blockersErrorMessage, studentBlockers.isEmpty {
                UfuqGlassCard {
                    Label("Unable to load blockers", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    Text(blockersErrorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Try again") { blockersReloadToken += 1 }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .frame(minHeight: 44, alignment: .leading)
                }
            } else if studentBlockers.isEmpty {
                UfuqGlassCard {
                    Text("No blockers or escalations recorded for this student.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: UfuqTheme.compactSpacing) {
                    ForEach(studentBlockers.prefix(5)) { report in
                        Button {
                            selectedBlockerForDetail = report
                        } label: {
                            UfuqGlassCard {
                                HStack(spacing: 8) {
                                    SupervisionStatusBadge(
                                        text: report.status == .resolved ? "Resolved" : (report.isEscalated ? "Escalated" : "Open"),
                                        color: SupervisionToneStyle.color(
                                            for: report.status == .resolved ? .approved : (report.isEscalated ? .attention : .review),
                                            colorScheme: colorScheme
                                        )
                                    )
                                    if report.isSupervisorInitiated {
                                        Text("Supervisor escalation")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(UfuqTheme.action)
                                    }
                                    Spacer(minLength: 0)
                                    Text(report.createdAt.formatted(.dateTime.day().month(.abbreviated)))
                                        .font(.footnote)
                                        .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                                }

                                Text(report.text)
                                    .font(.callout)
                                    .foregroundStyle(UfuqTheme.ink)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .lineLimit(4)

                                if report.status == .resolved {
                                    Divider()
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(blockerResolverLabel(for: report))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(SupervisionToneStyle.color(for: .approved, colorScheme: colorScheme))
                                        if let resolvedAt = report.resolvedAt {
                                            Text("Resolved \(resolvedAt.formatted(date: .abbreviated, time: .shortened))")
                                                .font(.subheadline)
                                                .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                                        }
                                        if let note = report.resolutionNote, !note.isEmpty {
                                            Text(note)
                                                .font(.subheadline)
                                                .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                                                .multilineTextAlignment(.leading)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !isDemo && hasExistingSupervisorEscalation {
                Text("An escalation is already open for this stage.")
                    .font(.subheadline)
                    .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func blockerResolverLabel(for report: ProjectBlocker) -> String {
        guard let resolverID = report.resolvedBy else { return "Resolved" }
        if resolverID == session.account?.id { return "Resolved by you" }
        if projectSupervisorIDs.contains(resolverID) { return "Resolved by supervisor" }
        return "Resolved by coordinator"
    }

    private var nextCheckInSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Next check-in")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            SupervisorNextCheckInCard(
                checkIn: displayedCheckIn,
                isDemo: isDemo,
                isLoading: !isDemo && isLoadingCheckIn,
                errorMessage: isDemo ? nil : checkInErrorMessage,
                onRetry: { checkInReloadToken += 1 }
            )
        }
    }

    @MainActor
    private func loadNextCheckIn() async {
        guard !isDemo else { return }
        guard let uid = session.account?.id, session.role == .supervisor else {
            liveCheckIn = nil
            checkInErrorMessage = nil
            return
        }

        isLoadingCheckIn = true
        checkInErrorMessage = nil
        defer { isLoadingCheckIn = false }

        do {
            let inbox = try await FirebaseMeetingService().load(
                uid: uid,
                role: .supervisor,
                projectID: student.projectID,
                resolveNames: false
            )
            let teamMeetings = try await FirebaseTeamMeetingService().load(
                projects: inbox.projects,
                uid: uid
            )
            guard !Task.isCancelled else { return }

            let now = Date()
            if let project = inbox.project(student.projectID) {
                projectSupervisorIDs = Set(project.supervisorIDs)
            }

            let individualCandidates: [SupervisorCheckInInfo] = inbox.requests.compactMap { req in
                guard req.studentID == student.studentID,
                      req.listState(uid: uid, role: .supervisor, active: inbox.active(req), at: now) == .confirmed,
                      req.startsAt >= now else { return nil }
                let platform = req.mode == .teams ? "Microsoft Teams" : "In person"
                let teamsURL = req.teamsLink.flatMap { MeetingRequest.teamsURL($0) }
                return SupervisorCheckInInfo(date: req.startsAt, platform: platform, meetingURL: teamsURL)
            }

            let teamCandidates: [SupervisorCheckInInfo] = teamMeetings.compactMap { meeting in
                let isActive = inbox.project(meeting.projectID)?.status == .active
                guard meeting.participantIDs.contains(student.studentID),
                      meeting.listState(uid: uid, active: isActive, at: now) == .confirmed,
                      meeting.startsAt >= now else { return nil }
                let platform = meeting.mode == .teams ? "Microsoft Teams (Team)" : "In person (Team)"
                let teamsURL = meeting.teamsLink.flatMap { MeetingRequest.teamsURL($0) }
                return SupervisorCheckInInfo(date: meeting.startsAt, platform: platform, meetingURL: teamsURL)
            }

            liveCheckIn = (individualCandidates + teamCandidates).min(by: { $0.date < $1.date })
        } catch {
            guard !Task.isCancelled else { return }
            checkInErrorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadStudentBlockers() async {
        guard !isDemo else { return }
        guard session.account != nil, session.role == .supervisor else {
            studentBlockers = []
            blockersErrorMessage = nil
            return
        }

        isLoadingBlockers = true
        blockersErrorMessage = nil
        defer { isLoadingBlockers = false }

        do {
            let loaded = try await FirebaseProjectBlockerService(projectID: student.projectID)
                .load(studentID: student.studentID)
            guard !Task.isCancelled else { return }
            studentBlockers = loaded
        } catch {
            guard !Task.isCancelled else { return }
            blockersErrorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadFeedback() async {
        if isDemo {
            #if DEBUG
            if !student.previewFeedback.isEmpty {
                feedbackState = .loaded(student.previewFeedback)
            } else if student.latestSubmission != nil {
                feedbackState = .loaded([])
            } else {
                feedbackState = .noSubmission
            }
            #else
            feedbackState = .noSubmission
            #endif
            return
        }

        guard let submissionID = student.latestSubmission?.id, !submissionID.isEmpty else {
            feedbackState = .noSubmission
            return
        }

        feedbackState = .loading
        let result = await SupervisorDashboardService().fetchSubmissionReviews(
            submissionID: submissionID,
            projectID: student.projectID,
            milestoneID: student.currentMilestoneID
        )
        guard !Task.isCancelled else { return }
        feedbackState = result
    }
}

// MARK: - Shared Submission Card & Tone Styling

struct SupervisorSubmissionCard: View {
    let submission: ProgressSubmissionSummary

    var body: some View {
        CheckpointProgressSection(title: "Submitted revision \(submission.version)") {

            Text("Submitted \(submission.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)

            if let fields = submission.fieldResponses {
                ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                    if field.type == .text {
                        Text(field.title).font(.subheadline.weight(.semibold))
                        Text(field.text.isEmpty ? "Not provided" : field.text)
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
            } else {
            if !submission.completedWork.isEmpty {
                Text(submission.completedWork)
                    .font(.subheadline)
            }

            if !submission.individualContribution.isEmpty {
                Text("Individual contribution: \(submission.individualContribution)")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }

            if !submission.nextAction.isEmpty {
                Text("Next action: \(submission.nextAction)")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }

            }

            if !submission.evidenceFiles.isEmpty {
                Divider()
                ForEach(submission.evidenceFiles) { file in
                    Label(
                        "\(file.fileName) · \(ByteCountFormatter.string(fromByteCount: Int64(file.byteCount), countStyle: .file))",
                        systemImage: "doc"
                    )
                    .font(.caption)
                }
            }
        }
    }
}

enum SupervisionToneStyle {
    static func color(for tone: SupervisionTone, colorScheme: ColorScheme) -> Color {
        switch tone {
        case .review:
            return colorScheme == .dark
                ? UfuqTheme.gold
                : Color(red: 0.50, green: 0.31, blue: 0.05)
        case .revision:
            return UfuqTheme.action
        case .attention:
            return colorScheme == .dark
                ? Color(red: 1, green: 0.60, blue: 0.60)
                : Color(red: 0.72, green: 0.15, blue: 0.18)
        case .approved:
            return colorScheme == .dark
                ? Color(red: 0.52, green: 0.88, blue: 0.66)
                : Color(red: 0.10, green: 0.45, blue: 0.24)
        case .active:
            return UfuqTheme.ink
        case .neutral:
            return .secondary
        }
    }
}

struct SupervisionCapsuleButtonStyle: ButtonStyle {
    var isPrimary: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = if !isEnabled {
            UfuqTheme.ink.opacity(colorScheme == .dark ? 0.16 : 0.10)
        } else if isPrimary {
            colorScheme == .dark ? Color(red: 182 / 255, green: 156 / 255, blue: 1) : UfuqTheme.ink
        } else {
            UfuqTheme.surface
        }

        let foreground: Color = if !isEnabled {
            UfuqTheme.ink.opacity(colorScheme == .dark ? 0.84 : 0.72)
        } else if isPrimary {
            colorScheme == .dark ? UfuqTheme.background : UfuqTheme.surface
        } else {
            UfuqTheme.ink
        }

        configuration.label
            .font(.callout.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(foreground)
            .background(fill, in: Capsule())
            .overlay {
                if !isPrimary || !isEnabled {
                    Capsule()
                        .strokeBorder(UfuqTheme.border, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

// MARK: - Supervisor-Initiated Escalation Sheet (Priority 4)

struct SupervisorEscalateConcernSheet: View {
    let studentName: String
    let projectID: String
    let projectTitle: String
    let studentID: String
    let supervisorID: String
    let milestoneID: String?
    let milestoneTitle: String
    let onSubmitted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var reasonText = ""
    @State private var category: ProjectBlocker.Category = .timeManagement
    @State private var urgency: ProjectBlocker.Urgency = .high
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var validatedReason: String? {
        ProjectBlocker.validatedText(reasonText)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    UfuqGlassCard {
                        Text(studentName)
                            .font(.headline)
                        Text(projectTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if milestoneID != nil, !milestoneTitle.isEmpty {
                            Text("Milestone: \(milestoneTitle)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                        }
                        Text("This escalation will be marked as submitted by you (academic supervisor) and sent directly to the cohort coordinator.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    UfuqGlassCard {
                        Text("Category")
                            .font(.subheadline.weight(.semibold))
                        Picker("Category", selection: $category) {
                            ForEach(ProjectBlocker.Category.allCases, id: \.self) { value in
                                Text(value.title).tag(value)
                            }
                        }
                        .pickerStyle(.menu)

                        Divider()

                        Text("Urgency")
                            .font(.subheadline.weight(.semibold))
                        Picker("Urgency", selection: $urgency) {
                            ForEach(ProjectBlocker.Urgency.allCases, id: \.self) { level in
                                Text(level.title).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)

                        Divider()

                        Text("Escalation reason")
                            .font(.subheadline.weight(.semibold))
                        TextEditor(text: $reasonText)
                            .frame(minHeight: 110)
                            .padding(8)
                            .scrollContentBackground(.hidden)
                            .background(
                                UfuqTheme.background.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                                    .allowsHitTesting(false)
                            }

                        let charCount = reasonText.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
                        Text("\(charCount) / \(ProjectBlocker.limit) characters")
                            .font(.caption2)
                            .foregroundStyle(charCount > ProjectBlocker.limit ? UfuqTheme.destructive : .secondary)
                    }

                    if let errorMessage {
                        UfuqGlassCard {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                        }
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            HStack(spacing: UfuqTheme.compactSpacing) {
                                ProgressView()
                                    .tint(colorScheme == .dark ? UfuqTheme.background : UfuqTheme.surface)
                                Text("Submitting escalation…")
                            }
                        } else {
                            Text("Escalate to coordinator")
                        }
                    }
                    .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                    .disabled(isSubmitting || validatedReason == nil)
                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { WorkspaceBackground().ignoresSafeArea() }
            .navigationTitle("Escalate Concern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSubmitting)
                }
            }
        }
    }

    @MainActor
    private func submit() async {
        guard let reason = validatedReason, !supervisorID.isEmpty else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            try await FirebaseProjectBlockerService(projectID: projectID).escalateConcern(
                studentID: studentID,
                supervisorID: supervisorID,
                milestoneID: milestoneID,
                text: reason,
                category: category,
                urgency: urgency
            )
            onSubmitted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#if DEBUG
#Preview("Review Composer (Approve Milestone) — Dark") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: .previewPendingReview,
            isDemo: true,
            previewInitialDecision: .approved,
            previewInitialFeedback: "Clear navigation prototype and strong alignment with placement objectives.",
            previewInitialSelectedSkills: [.problemSolving, .communication]
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Review Composer (Request Changes) — Dark") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: .previewPendingReview,
            isDemo: true,
            previewInitialDecision: .changesRequested,
            previewInitialFeedback: "Please expand the usability test notes and clarify your individual contribution.",
            previewInitialRequestedChanges: ["Attach usability test summary", "Clarify individual contribution"]
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Review Composer (Invalid Feedback) — Dark") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: .previewPendingReview,
            isDemo: true,
            previewInitialDecision: .changesRequested,
            previewInitialFeedback: "   ",
            previewInitialValidationError: .emptyFeedback
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Historical Revision (Read-Only) — Dark") {
    let pendingItem = SupervisorMoodleItem.previewPendingReview
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: pendingItem,
            isDemo: true,
            initialSelectedSubmissionID: pendingItem.revisions.last?.id
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Milestone Approved Confirmation — Dark") {
    ZStack {
        WorkspaceBackground().ignoresSafeArea()
        SupervisorReviewConfirmationOverlay(decision: .approved, onDone: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Changes Requested Confirmation — Dark") {
    ZStack {
        WorkspaceBackground().ignoresSafeArea()
        SupervisorReviewConfirmationOverlay(decision: .changesRequested, onDone: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Submission Details (Empty Submission) — Dark") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: SupervisorMoodleItem(queueItem: SupervisionSnapshot.previewSample.queueItems[0]),
            isDemo: true
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Submission Details (Feedback Error) — Dark") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: SupervisorMoodleItem(student: SupervisionSnapshot.previewSample.assignedStudents[2]),
            isDemo: false,
            previewFeedbackOverride: .failed("Unable to reach Firestore.")
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Student Notified Confirmation — Dark") {
    let sampleStudent = SupervisionSnapshot.previewSample.assignedStudents[2]
    ZStack {
        WorkspaceBackground().ignoresSafeArea()
        SupervisorProgressUpdateNotifiedOverlay(
            studentName: sampleStudent.studentLabel,
            projectTitle: sampleStudent.projectTitle,
            onDone: {}
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Request Progress Update (Loading) — Dark") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true,
            initialRequestState: .sending
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Request Progress Update (Unavailable) — Dark") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true,
            initialRequestState: .unavailable
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Request Progress Update (Error) — Dark") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true,
            initialRequestState: .failed("Unable to reach Firestore.")
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Student Progress (Journey Collapsed) — Dark") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true,
            initialTimeline: .previewSupervisorSample,
            initialExpanded: false
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Student Progress (Journey Expanded) — Dark") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true,
            initialTimeline: .previewSupervisorSample,
            initialExpanded: true
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Student Progress (Journey Expanded) — Light") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true,
            initialTimeline: .previewSupervisorSample,
            initialExpanded: true
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

private extension JourneyTimeline {
    static var previewSupervisorSample: JourneyTimeline {
        let now = Date()
        let day: TimeInterval = 86_400
        let milestones: [Milestone] = [
            Milestone(
                id: "preview-m1",
                projectID: "preview-project",
                studentID: "preview-student",
                stage: .launch,
                instructions: "Submit project proposal.",
                requiredEvidence: ["Proposal PDF"],
                dueAt: now.addingTimeInterval(-35 * day),
                moodleURL: nil,
                reviewerID: "preview-sup",
                status: .approved,
                exemptionReason: nil,
                approvedAt: now.addingTimeInterval(-36 * day)
            ),
            Milestone(
                id: "preview-m2",
                projectID: "preview-project",
                studentID: "preview-student",
                stage: .orbit,
                instructions: "Biweekly reflection 1.",
                requiredEvidence: ["Reflection"],
                dueAt: now.addingTimeInterval(-21 * day),
                moodleURL: nil,
                reviewerID: "preview-sup",
                status: .approved,
                exemptionReason: nil,
                approvedAt: now.addingTimeInterval(-22 * day)
            ),
            Milestone(
                id: "preview-m3",
                projectID: "preview-project",
                studentID: "preview-student",
                stage: .firstContact,
                instructions: "Biweekly reflection 2.",
                requiredEvidence: ["Reflection"],
                dueAt: now.addingTimeInterval(-10 * day),
                moodleURL: nil,
                reviewerID: "preview-sup",
                status: .approved,
                exemptionReason: nil,
                approvedAt: now.addingTimeInterval(-11 * day)
            ),
            Milestone(
                id: "preview-m4",
                projectID: "preview-project",
                studentID: "preview-student",
                stage: .checkpoint,
                instructions: "Attach usability test summary and contribution update.",
                requiredEvidence: ["Prototype PDF", "Test summary"],
                dueAt: now.addingTimeInterval(3 * day),
                moodleURL: nil,
                reviewerID: "preview-sup",
                status: .changesRequested,
                exemptionReason: nil,
                approvedAt: nil
            ),
            Milestone(
                id: "preview-m5",
                projectID: "preview-project",
                studentID: "preview-student",
                stage: .alignment,
                instructions: "Biweekly reflection 4.",
                requiredEvidence: ["Reflection"],
                dueAt: now.addingTimeInterval(17 * day),
                moodleURL: nil,
                reviewerID: "preview-sup",
                status: .upcoming,
                exemptionReason: nil,
                approvedAt: nil
            ),
            Milestone(
                id: "preview-m6",
                projectID: "preview-project",
                studentID: "preview-student",
                stage: .finalOrbit,
                instructions: "Thesis and ES reflection.",
                requiredEvidence: ["Thesis PDF"],
                dueAt: now.addingTimeInterval(31 * day),
                moodleURL: nil,
                reviewerID: "preview-sup",
                status: .upcoming,
                exemptionReason: nil,
                approvedAt: nil
            ),
            Milestone(
                id: "preview-m7",
                projectID: "preview-project",
                studentID: "preview-student",
                stage: .landing,
                instructions: "Demo and viva voce.",
                requiredEvidence: ["Presentation deck"],
                dueAt: now.addingTimeInterval(45 * day),
                moodleURL: nil,
                reviewerID: "preview-sup",
                status: .upcoming,
                exemptionReason: nil,
                approvedAt: nil
            )
        ]
        return JourneyTimeline(milestones: milestones)
    }
}
#endif
