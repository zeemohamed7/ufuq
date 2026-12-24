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
    @State private var showingUnavailableNotice = false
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

                moodleActionSection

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
        .navigationTitle("Moodle Submission")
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
        UfuqCard {
            Text(item.studentLabel)
                .font(.title3.bold())

            Text("\(item.projectTitle) · \(item.stageName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            SupervisionStatusBadge(text: effectiveStatusLabel, color: effectiveStatusColor)

            if let dueAt = item.dueAt {
                Text("\(item.milestoneTitle) · Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.subheadline.weight(.semibold))
            } else {
                Text(item.milestoneTitle)
                    .font(.subheadline.weight(.semibold))
            }

            Text(isDemo ? "Submitted on Moodle" : item.statusHeadline)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var moodleActionSection: some View {
        if let moodleURL = item.moodleURL {
            Link(destination: moodleURL) {
                HStack(spacing: 6) {
                    Text("Open Moodle")
                    Image(systemName: "arrow.up.right")
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
        } else {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Button {
                    showingUnavailableNotice.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text("Open Moodle")
                        Image(systemName: "arrow.up.right")
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))

                if showingUnavailableNotice {
                    Text(
                        isDemo
                            ? "No external Moodle submission URL is configured for this preview record."
                            : "No Moodle link is configured on this milestone yet."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                }
            }
        }
    }

    // MARK: - Structured Progress Update

    private func progressUpdateSection(_ submission: ProgressSubmissionSummary) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Progress update")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            UfuqCard {
                HStack(alignment: .firstTextBaseline, spacing: UfuqTheme.compactSpacing) {
                    Text("Revision v\(submission.version)")
                        .font(.headline)

                    Spacer(minLength: 0)

                    Text("Submitted \(submission.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !submission.completedWork.isEmpty {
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

            UfuqCard {
                Text("No submitted revision yet")
                    .font(.subheadline.weight(.semibold))

                Text("No submitted progress update has been recorded in Firestore for this milestone yet.")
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

            UfuqCard {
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

            UfuqCard {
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

            UfuqCard {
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
                UfuqCard {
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
                UfuqCard {
                    Text("Historical revision v\(submission.version) (read-only)")
                        .font(.subheadline.weight(.semibold))

                    Text("Review decisions can only be submitted on the latest pending revision.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                UfuqCard {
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
    @State private var timeline: JourneyTimeline?
    @State private var failed = false
    private let hasInitialRequestStateOverride: Bool

    init(
        student: AssignedStudentRecord,
        isDemo: Bool,
        initialRequestState: SupervisorProgressUpdateRequestState = .idle
    ) {
        self.student = student
        self.isDemo = isDemo
        self._requestState = State(initialValue: initialRequestState)
        self.hasInitialRequestStateOverride = initialRequestState != .idle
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
        return nil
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
                    latestFeedback: latestFeedback
                )

                requestProgressUpdateSection

                evidenceSection

                approvedMilestonesSection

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
        .overlay {
            if showingNotifiedOverlay {
                SupervisorProgressUpdateNotifiedOverlay(
                    studentName: student.studentLabel,
                    projectTitle: student.projectTitle
                ) {
                    showingNotifiedOverlay = false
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
            Text("Approved milestones")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            SupervisorApprovedMilestonesCard(milestones: student.approvedMilestones)
        }
    }

    private var workspaceToolsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Project workspace")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                if !isDemo {
                    ProjectDiscussionCard(projectID: student.projectID, studentID: student.studentID)
                    Divider().padding(.leading, 51)
                    NavigationLink { ProjectFilesView(projectID: student.projectID) } label: {
                        ProjectProgressRow(title: "Shared files", subtitle: "Project PDFs",
                                           icon: "folder", tint: UfuqTheme.action)
                    }
                    Divider().padding(.leading, 51)
                    NavigationLink {
                        ProjectBlockersView(projectID: student.projectID, studentID: student.studentID)
                    } label: {
                        ProjectProgressRow(title: "Project blockers", subtitle: "View reports", icon: "flag", tint: UfuqTheme.gold)
                    }
                    Divider().padding(.leading, 51)
                }
                Button { expanded.toggle() } label: {
                    ProjectProgressRow(
                        title: "All milestones",
                        subtitle: "\(milestoneCountLabel) approved",
                        icon: "text.alignleft",
                        tint: .mint,
                        chevron: expanded ? "chevron.up" : "chevron.down"
                    )
                }
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")

                if expanded {
                    milestonesTimeline
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }

            NavigationLink { ReviewsView(isDemo: isDemo) } label: {
                Label("Open submission reviews", systemImage: "doc.text.magnifyingglass")
                    .frame(minHeight: 44)
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private var milestonesTimeline: some View {
        if isDemo {
            ForEach(student.approvedMilestones) { item in
                Text(item.title)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 12)
            }
        } else if let timeline {
            if timeline.nodes.isEmpty {
                Text("No milestones assigned")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 16)
            }
            ForEach(timeline.nodes) { node in
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(node.title ?? node.stage.workspaceTitle).font(.subheadline.bold())
                    Text(node.milestone?.stageStatusTitle(dueDate: node.dueDate) ?? "Awaiting assignment")
                    if let date = node.dueDate {
                        Text("Due \(date.formatted(date: .abbreviated, time: .omitted))")
                    }
                    if let date = node.milestone?.approvedAt {
                        Text("Approved \(date.formatted(date: .abbreviated, time: .omitted))")
                    }
                }
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            }
        } else if failed {
            Button("Couldn’t load milestones. Try again.") { failed = false }
                .frame(minHeight: 44)
        } else {
            ProgressView()
                .padding()
                .task {
                    guard let uid = session.account?.id, session.role == .supervisor else {
                        failed = true
                        return
                    }
                    do {
                        let project = try await FirebaseProjectMessagingService().project(id: student.projectID)
                        let result = try await FirebaseProjectService().journey(
                            project: project,
                            uid: uid,
                            role: .supervisor,
                            studentID: student.studentID
                        )
                        if !Task.isCancelled && session.account?.id == uid {
                            timeline = result
                        }
                    } catch {
                        if !Task.isCancelled { failed = true }
                    }
                }
        }
    }

    private var nextCheckInSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Next check-in")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            SupervisorNextCheckInCard(checkIn: displayedCheckIn, isDemo: isDemo)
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
        UfuqCard {
            Text("Submitted revision v\(submission.version)")
                .font(.headline)

            Text("Submitted \(submission.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !submission.completedWork.isEmpty {
                Text(submission.completedWork)
                    .font(.subheadline)
            }

            if !submission.individualContribution.isEmpty {
                Text("Individual contribution: \(submission.individualContribution)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !submission.nextAction.isEmpty {
                Text("Next action: \(submission.nextAction)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        let fill: Color = if isPrimary {
            colorScheme == .dark ? Color(red: 182 / 255, green: 156 / 255, blue: 1) : UfuqTheme.ink
        } else {
            UfuqTheme.surface
        }

        let foreground: Color = if isPrimary {
            colorScheme == .dark ? UfuqTheme.background : UfuqTheme.surface
        } else {
            UfuqTheme.ink
        }

        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(foreground)
            .background(fill, in: Capsule())
            .overlay {
                if !isPrimary {
                    Capsule()
                        .strokeBorder(UfuqTheme.border, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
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

#Preview("Moodle Submission (Empty Submission) — Dark") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: SupervisorMoodleItem(queueItem: SupervisionSnapshot.previewSample.queueItems[0]),
            isDemo: true
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Moodle Submission (Feedback Error) — Dark") {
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

#Preview("Student Progress — Dark") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Student Progress — Light") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}
#endif
