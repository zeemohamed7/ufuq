//
//  SupervisorProgressComponents.swift
//  Ufuq
//
//  Created by Widad Mohamed on 18/12/2026.
//

import SwiftUI
import UfuqModels

// MARK: - 1. Student Progress Summary Card

struct SupervisorProgressSummaryCard: View {
    let student: AssignedStudentRecord
    let statusColor: Color
    let latestFeedback: SubmissionReviewSummary?

    private var summaryNoteText: String? {
        let trimmedInstructions = student.currentInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedInstructions.isEmpty {
            return trimmedInstructions
        }
        if let feedback = latestFeedback?.feedback, !feedback.isEmpty {
            return feedback
        }
        return nil
    }

    var body: some View {
        UfuqCard {
            Text(student.studentLabel)
                .font(.title2.bold())

            Text(student.projectTitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            SupervisionStatusBadge(text: student.detailStatusLabel, color: statusColor)

            if let dueAt = student.currentDueAt {
                Text("\(student.currentMilestoneTitle) · Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.subheadline.weight(.semibold))
            } else {
                Text(student.currentMilestoneTitle)
                    .font(.subheadline.weight(.semibold))
            }

            if student.applicableMilestonesCount > 0 {
                Text("\(student.approvedMilestonesCount) of \(student.applicableMilestonesCount) milestones approved")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No applicable stages")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let summaryNoteText {
                Text(summaryNoteText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 2. Evidence & Read-Only Feedback Card

struct SupervisorProgressEvidenceCard: View {
    let student: AssignedStudentRecord
    let feedbackState: SupervisorReviewFeedbackState
    let isDemo: Bool
    let onRetryFeedback: () -> Void

    @State private var showingMoodleUnavailable = false

    private var hasPreviousSubmission: Bool {
        student.previousSubmissionsCount > 0 || student.latestSubmission?.previousSubmissionID != nil
    }

    var body: some View {
        UfuqCard {
            if let submission = student.latestSubmission {
                submissionEvidenceContent(submission)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No submitted evidence yet")
                        .font(.subheadline.weight(.medium))

                    Text("No submitted revision has been recorded for this milestone yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            feedbackContent

            moodleLinkControl
        }
    }

    @ViewBuilder
    private func submissionEvidenceContent(_ submission: ProgressSubmissionSummary) -> some View {
        if !submission.evidenceFiles.isEmpty {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                ForEach(submission.evidenceFiles) { file in
                    SupervisorEvidenceFileRow(file: file, fallbackDate: submission.submittedAt)
                }
            }
        }

        if submission.imageCount > 0 {
            Text(submission.imageCount == 1 ? "1 attached image" : "\(submission.imageCount) attached images")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if hasPreviousSubmission || !submission.completedWork.isEmpty || !submission.individualContribution.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("Reflection & contribution")
                    .font(.subheadline.weight(.medium))

                if hasPreviousSubmission {
                    Text("Previous checkpoint submission")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !isDemo {
                    if !submission.completedWork.isEmpty {
                        Text(submission.completedWork)
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
                }
            }
        }
    }

    @ViewBuilder
    private var feedbackContent: some View {
        switch feedbackState {
        case .noSubmission:
            EmptyView()

        case .loading:
            HStack(spacing: UfuqTheme.compactSpacing) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading supervisor feedback…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .loaded(let reviews):
            if let latest = reviews.first {
                VStack(alignment: .leading, spacing: 4) {
                    if !latest.feedback.isEmpty {
                        Text(latest.feedback)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UfuqTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(latest.decisionLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UfuqTheme.ink)
                    }

                    if !isDemo && !latest.requestedChanges.isEmpty {
                        ForEach(Array(latest.requestedChanges.enumerated()), id: \.offset) { _, change in
                            Text("• \(change)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("No supervisor feedback recorded yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .permissionDenied:
            Text("Supervisor feedback could not be loaded (permission unavailable).")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .failed:
            HStack(alignment: .firstTextBaseline, spacing: UfuqTheme.compactSpacing) {
                Text("Unable to load supervisor feedback.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Retry", action: onRetryFeedback)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
            }
        }
    }

    @ViewBuilder
    private var moodleLinkControl: some View {
        if let moodleURL = student.moodleURL {
            Link(destination: moodleURL) {
                HStack(spacing: 6) {
                    Text("View evidence on Moodle")
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    showingMoodleUnavailable.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text("View evidence on Moodle")
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showingMoodleUnavailable {
                    Text(
                        isDemo
                            ? "No external Moodle link is configured for this preview record."
                            : "No Moodle link is configured on this milestone yet."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Shared Evidence File Row & Feedback History

struct SupervisorEvidenceFileRow: View {
    let file: EvidenceFileSummary
    let fallbackDate: Date

    private var metadataLine: String {
        let date = file.uploadedAt ?? fallbackDate
        let dateText = date.formatted(.dateTime.day().month(.abbreviated))
        return "\(file.shortFileTypeLabel) · \(file.formattedByteCount) · Submitted \(dateText)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(file.displayTitle)
                .font(.subheadline.weight(.medium))

            Text(metadataLine)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SupervisorFeedbackHistoryContent: View {
    let feedbackState: SupervisorReviewFeedbackState
    let onRetry: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch feedbackState {
        case .noSubmission:
            Text("No submitted revision is selected for feedback review.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

        case .loading:
            HStack(spacing: UfuqTheme.compactSpacing) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading supervisor feedback…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

        case .loaded(let reviews):
            if reviews.isEmpty {
                Text("No supervisor feedback has been recorded for this revision yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    ForEach(Array(reviews.enumerated()), id: \.element.id) { index, review in
                        if index > 0 {
                            Divider()
                        }
                        reviewEntry(review)
                    }
                }
            }

        case .permissionDenied:
            Text("Supervisor feedback could not be loaded (permission unavailable).")
                .font(.subheadline)
                .foregroundStyle(.secondary)

        case .failed(let message):
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Unable to load supervisor feedback.")
                    .font(.subheadline.weight(.semibold))

                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Retry", action: onRetry)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                    .frame(minHeight: 44, alignment: .leading)
            }
        }
    }

    private func reviewEntry(_ review: SubmissionReviewSummary) -> some View {
        let tone: SupervisionTone = review.decision == .approved ? .approved : .revision
        let badgeColor = SupervisionToneStyle.color(for: tone, colorScheme: colorScheme)

        return VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                SupervisionStatusBadge(text: review.decisionLabel, color: badgeColor)

                Spacer(minLength: 0)

                Text(review.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !review.feedback.isEmpty {
                Text(review.feedback)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !review.requestedChanges.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Requested changes")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(Array(review.requestedChanges.enumerated()), id: \.offset) { _, change in
                        Text("• \(change)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !review.verifiedSkills.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Verified skills")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text(review.verifiedSkills.map(\.displayName).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.action)
                }
            }
        }
    }
}

// MARK: - 3. Approved Milestones Card

struct SupervisorApprovedMilestonesCard: View {
    let milestones: [ApprovedMilestoneSummary]

    var body: some View {
        UfuqCard {
            if milestones.isEmpty {
                Text("No approved milestones yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    ForEach(milestones) { milestone in
                        Text(rowTitle(for: milestone))
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func rowTitle(for milestone: ApprovedMilestoneSummary) -> String {
        if let date = milestone.approvedAt ?? milestone.dueAt {
            return "\(date.formatted(.dateTime.day().month(.abbreviated))) · \(milestone.title)"
        }
        return milestone.title
    }
}

// MARK: - 4. Next Check-In Card

struct SupervisorNextCheckInCard: View {
    let checkIn: SupervisorCheckInInfo?
    let isDemo: Bool
    var isLoading: Bool = false
    var errorMessage: String? = nil
    var onRetry: (() -> Void)? = nil

    @State private var showingTeamsUnavailable = false

    private var isTeamsCheckIn: Bool {
        guard let checkIn else { return false }
        return checkIn.meetingURL != nil || checkIn.platform.localizedCaseInsensitiveContains("teams")
    }

    var body: some View {
        UfuqCard {
            if isLoading {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    ProgressView()
                    Text("Loading upcoming check-in…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if let errorMessage {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Label("Unable to load check-in", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let onRetry {
                        Button("Try again", action: onRetry)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
            } else if let checkIn {
                VStack(alignment: .leading, spacing: 4) {
                    Text(formattedCheckInDate(checkIn.date))
                        .font(.subheadline.weight(.medium))

                    Text(checkIn.platform)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let meetingURL = checkIn.meetingURL,
                   meetingURL.scheme?.lowercased() == "https" {
                    Link(destination: meetingURL) {
                        HStack(spacing: 6) {
                            Text("Open Teams")
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(SupervisorOutlineActionButtonStyle())
                } else if isTeamsCheckIn {
                    Button {
                        showingTeamsUnavailable.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Open Teams")
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(SupervisorOutlineActionButtonStyle())

                    if showingTeamsUnavailable {
                        Text("No Microsoft Teams link is configured for this check-in yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("No upcoming confirmed check-ins scheduled.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func formattedCheckInDate(_ date: Date) -> String {
        let dayMonth = date.formatted(.dateTime.day().month(.abbreviated))
        let time = date.formatted(.dateTime.hour().minute())
        return "\(dayMonth) · \(time)"
    }
}

// MARK: - Bordered Action Button Style (Open Teams)

struct SupervisorOutlineActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, UfuqTheme.spacing)
            .padding(.vertical, UfuqTheme.contentSpacing)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(UfuqTheme.ink)
            .background(
                UfuqTheme.surface,
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
    }
}

// MARK: - 5. Review Decision Composer Card (Live Transaction Connected)

struct SupervisorReviewDecisionCard: View {
    let submissionVersion: Int
    let onSubmit: ((SupervisorReviewDecisionDraft) async throws -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var decision: ReviewDecision
    @State private var feedbackText: String
    @State private var requestedChanges: [String]
    @State private var pendingChangeText = ""
    @State private var selectedSkills: Set<SkillCluster>
    @State private var validationError: SupervisorReviewValidationError?
    @State private var isSubmitting = false
    @State private var submissionErrorMessage: String?
    @State private var showingBackendUnavailable = false

    init(
        submissionVersion: Int,
        initialDecision: ReviewDecision = .approved,
        initialFeedback: String = "",
        initialRequestedChanges: [String] = [],
        initialSelectedSkills: [SkillCluster] = [],
        initialValidationError: SupervisorReviewValidationError? = nil,
        onSubmit: ((SupervisorReviewDecisionDraft) async throws -> Void)? = nil
    ) {
        self.submissionVersion = submissionVersion
        self.onSubmit = onSubmit
        self._decision = State(initialValue: initialDecision)
        self._feedbackText = State(initialValue: initialFeedback)
        self._requestedChanges = State(initialValue: initialRequestedChanges)
        self._selectedSkills = State(
            initialValue: initialDecision == .approved ? Set(initialSelectedSkills) : []
        )
        self._validationError = State(initialValue: initialValidationError)
    }

    private var trimmedFeedbackLength: Int {
        feedbackText.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    private var isFeedbackOverLimit: Bool {
        trimmedFeedbackLength > SupervisorReviewValidator.maxFeedbackLength
    }

    var body: some View {
        UfuqCard {
            Text("Decision for revision v\(submissionVersion)")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            decisionSelector
                .disabled(isSubmitting)

            feedbackInputSection
                .disabled(isSubmitting)

            if decision == .changesRequested {
                requiredChangesSection
                    .disabled(isSubmitting)
            } else {
                verifiedSkillsSection
                    .disabled(isSubmitting)
            }

            if let validationError {
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                        .accessibilityHidden(true)

                    Text(validationError.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }

            if let submissionErrorMessage {
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                        .accessibilityHidden(true)

                    Text(submissionErrorMessage)
                        .font(.caption)
                        .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }

            if showingBackendUnavailable {
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)

                    Text("Inputs are valid. Sign in with an authorized supervisor account to submit live reviews.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }

            Button {
                validateAndAttemptSubmit()
            } label: {
                if isSubmitting {
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        ProgressView()
                            .tint(colorScheme == .dark ? UfuqTheme.background : UfuqTheme.surface)
                        Text("Submitting decision…")
                    }
                } else {
                    Text("Submit decision")
                }
            }
            .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
            .disabled(isSubmitting)

            if onSubmit == nil {
                Text("Preview mode: live submission is disabled.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Decision Selector

    private var decisionSelector: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 4) {
                    decisionPill(.approved, title: "Approve milestone")
                    decisionPill(.changesRequested, title: "Request changes")
                }
            } else {
                HStack(spacing: 4) {
                    decisionPill(.approved, title: "Approve milestone")
                    decisionPill(.changesRequested, title: "Request changes")
                }
            }
        }
        .padding(4)
        .background(
            UfuqTheme.background.opacity(colorScheme == .dark ? 0.55 : 0.7),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func decisionPill(_ option: ReviewDecision, title: String) -> some View {
        let isSelected = decision == option
        return Button {
            selectDecision(option)
        } label: {
            Text(title)
                .font(.caption.weight(isSelected ? .bold : .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(isSelected ? UfuqTheme.action : UfuqTheme.ink.opacity(0.82))
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(UfuqTheme.action.opacity(colorScheme == .dark ? 0.22 : 0.14))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func selectDecision(_ newDecision: ReviewDecision) {
        decision = newDecision
        if newDecision == .changesRequested {
            // Clear verified skills when requesting changes.
            selectedSkills.removeAll()
        }
        validationError = nil
        showingBackendUnavailable = false
    }

    // MARK: - Feedback Input

    private var feedbackInputSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Supervisor feedback")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer(minLength: UfuqTheme.compactSpacing)

                Text("\(trimmedFeedbackLength)/\(SupervisorReviewValidator.maxFeedbackLength)")
                    .font(.caption2)
                    .foregroundStyle(
                        isFeedbackOverLimit
                            ? SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme)
                            : .secondary
                    )
            }

            TextField(
                "Write constructive feedback for the student",
                text: $feedbackText,
                axis: .vertical
            )
            .font(.subheadline)
            .lineLimit(3...8)
            .padding(UfuqTheme.contentSpacing)
            .background(
                UfuqTheme.background.opacity(colorScheme == .dark ? 0.55 : 0.7),
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(
                        isFeedbackOverLimit
                            ? SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme)
                            : UfuqTheme.border,
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
            .accessibilityLabel("Supervisor feedback")
            .onChange(of: feedbackText) { _, _ in
                validationError = nil
                showingBackendUnavailable = false
            }
        }
    }

    // MARK: - Required Changes Input

    private var requiredChangesSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Required changes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if !requestedChanges.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(requestedChanges.enumerated()), id: \.offset) { index, change in
                        HStack(spacing: UfuqTheme.compactSpacing) {
                            Text("• \(change)")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button {
                                requestedChanges.remove(at: index)
                                validationError = nil
                                showingBackendUnavailable = false
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(UfuqTheme.destructive)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove required change: \(change)")
                        }
                    }
                }
            }

            HStack(spacing: UfuqTheme.compactSpacing) {
                TextField("Add a required change", text: $pendingChangeText)
                    .font(.subheadline)
                    .submitLabel(.done)
                    .onSubmit {
                        appendRequestedChange()
                    }
                    .padding(.horizontal, UfuqTheme.contentSpacing)
                    .frame(minHeight: 44)
                    .background(
                        UfuqTheme.background.opacity(colorScheme == .dark ? 0.55 : 0.7),
                        in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                            .strokeBorder(UfuqTheme.border, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .accessibilityLabel("Add a required change")
                    .onChange(of: pendingChangeText) { _, _ in
                        validationError = nil
                        showingBackendUnavailable = false
                    }

                Button("Add") {
                    appendRequestedChange()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .frame(minWidth: 48, minHeight: 44)
                .disabled(pendingChangeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func appendRequestedChange() {
        let trimmed = pendingChangeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.count > SupervisorReviewValidator.maxRequestedChangeLength {
            validationError = .requestedChangeTooLong(limit: SupervisorReviewValidator.maxRequestedChangeLength)
            return
        }
        if requestedChanges.count >= SupervisorReviewValidator.maxRequestedChangesCount {
            validationError = .tooManyRequestedChanges(limit: SupervisorReviewValidator.maxRequestedChangesCount)
            return
        }
        let exists = requestedChanges.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        if !exists {
            requestedChanges.append(trimmed)
        }
        pendingChangeText = ""
        validationError = nil
        showingBackendUnavailable = false
    }

    // MARK: - Verified Skills Selection (Approve Milestone Only)

    private var verifiedSkillsSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Verified skills (optional)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: UfuqTheme.compactSpacing),
                    count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
                ),
                spacing: UfuqTheme.compactSpacing
            ) {
                ForEach(SkillCluster.allCases, id: \.self) { cluster in
                    skillChip(cluster)
                }
            }
        }
    }

    private func skillChip(_ cluster: SkillCluster) -> some View {
        let isSelected = selectedSkills.contains(cluster)
        return Button {
            if isSelected {
                selectedSkills.remove(cluster)
            } else {
                selectedSkills.insert(cluster)
            }
            showingBackendUnavailable = false
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.caption)
                    .foregroundStyle(isSelected ? UfuqTheme.action : .secondary)
                    .accessibilityHidden(true)

                Text(cluster.displayName)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? UfuqTheme.action : UfuqTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .fill(
                        isSelected
                            ? UfuqTheme.action.opacity(colorScheme == .dark ? 0.20 : 0.12)
                            : UfuqTheme.background.opacity(colorScheme == .dark ? 0.50 : 0.65)
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(
                        isSelected ? UfuqTheme.action.opacity(0.45) : UfuqTheme.border,
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    // MARK: - Validation & Submission

    private func validateAndAttemptSubmit() {
        guard !isSubmitting else { return }

        let result = SupervisorReviewValidator.validate(
            decision: decision,
            rawFeedback: feedbackText,
            rawRequestedChanges: requestedChanges,
            pendingChangeInput: pendingChangeText,
            selectedSkills: Array(selectedSkills)
        )

        switch result {
        case .failure(let error):
            validationError = error
            submissionErrorMessage = nil
            showingBackendUnavailable = false
        case .success(let validatedDraft):
            if decision == .changesRequested {
                requestedChanges = validatedDraft.requestedChanges
                pendingChangeText = ""
                selectedSkills.removeAll()
            } else {
                selectedSkills = Set(validatedDraft.verifiedSkills)
            }
            validationError = nil
            submissionErrorMessage = nil

            guard let onSubmit else {
                showingBackendUnavailable = true
                return
            }

            showingBackendUnavailable = false
            isSubmitting = true
            Task { @MainActor in
                defer { isSubmitting = false }
                do {
                    try await onSubmit(validatedDraft)
                } catch {
                    submissionErrorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 6. Shared Confirmation Alert Overlays (Preview-Only Until Backend Connects)

struct SupervisorConfirmationAlertOverlay: View {
    let title: String
    let message: String
    var buttonTitle: String = "Done"
    let onDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.black
                .opacity(colorScheme == .dark ? 0.66 : 0.48)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(UfuqTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onDone) {
                    Text(buttonTitle)
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                .padding(.top, UfuqTheme.compactSpacing)
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 360, alignment: .leading)
            .background(
                UfuqTheme.surface,
                in: RoundedRectangle(cornerRadius: UfuqTheme.radius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

struct SupervisorReviewConfirmationOverlay: View {
    let decision: ReviewDecision
    let onDone: () -> Void

    private var titleText: String {
        switch decision {
        case .approved:
            return "Milestone approved"
        case .changesRequested:
            return "Changes requested"
        }
    }

    private var messageText: String {
        switch decision {
        case .approved:
            return "The student has been notified and their milestone progress is updated."
        case .changesRequested:
            return "The student has been notified to submit a revised update."
        }
    }

    var body: some View {
        SupervisorConfirmationAlertOverlay(
            title: titleText,
            message: messageText,
            onDone: onDone
        )
    }
}

struct SupervisorProgressUpdateNotifiedOverlay: View {
    let studentName: String
    let projectTitle: String
    let onDone: () -> Void

    private var messageText: String {
        let trimmedStudent = studentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedProject = projectTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let studentDisplay = trimmedStudent.isEmpty ? "The student" : trimmedStudent
        let projectDisplay = trimmedProject.isEmpty ? "this project" : trimmedProject
        return "\(studentDisplay) has received a request to update progress for \(projectDisplay)."
    }

    var body: some View {
        SupervisorConfirmationAlertOverlay(
            title: "Student has been notified",
            message: messageText,
            onDone: onDone
        )
    }
}

// MARK: - 7. Request Progress Update Section

enum SupervisorProgressUpdateRequestState: Equatable {
    case idle
    case loadingHistory
    case sending
    case cooldown(lastRequestedAt: Date, nextAvailableAt: Date, requestCount: Int)
    case limitReached(lastRequestedAt: Date, requestCount: Int)
    case ineligible(String)
    case unavailable
    case failed(String)

    var isActionDisabled: Bool {
        switch self {
        case .loadingHistory, .sending, .cooldown, .limitReached, .ineligible:
            return true
        case .idle, .unavailable, .failed:
            return false
        }
    }
}

struct SupervisorProgressUpdateRequestSection: View {
    let state: SupervisorProgressUpdateRequestState
    let onRequestTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var buttonLabelText: String {
        switch state {
        case .sending:
            return "Sending request…"
        case .loadingHistory:
            return "Checking reminder status…"
        case .cooldown:
            return "Reminder recently sent"
        case .limitReached:
            return "Reminder limit reached"
        case .idle, .ineligible, .unavailable, .failed:
            return "Request progress update"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Button(action: onRequestTap) {
                if state == .sending || state == .loadingHistory {
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        ProgressView()
                            .tint(colorScheme == .dark ? UfuqTheme.background : UfuqTheme.surface)
                        Text(buttonLabelText)
                    }
                } else {
                    Text(buttonLabelText)
                }
            }
            .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
            .disabled(state.isActionDisabled)
            .opacity(state.isActionDisabled && state != .sending && state != .loadingHistory ? 0.65 : 1)

            switch state {
            case .idle, .loadingHistory, .sending:
                EmptyView()

            case .cooldown(let lastRequestedAt, let nextAvailableAt, let count):
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)

                    Text("Last requested \(lastRequestedAt.formatted(date: .abbreviated, time: .shortened)) (\(count) of \(SupervisorProgressUpdateRequestRecord.maxRequestsPerMilestone)). Next reminder available \(nextAvailableAt.formatted(date: .abbreviated, time: .shortened)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .limitReached(let lastRequestedAt, let count):
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    Text("Maximum of \(count) reminders sent for this milestone (last sent \(lastRequestedAt.formatted(date: .abbreviated, time: .shortened))).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .ineligible(let reason):
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .unavailable:
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)

                    Text("Sending progress update requests is not available yet. Backend notification permissions are pending.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .failed(let message):
                UfuqCard {
                    HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Unable to send progress update request")
                                .font(.subheadline.weight(.semibold))

                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Button("Try again", action: onRequestTap)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
        }
    }
}

#if DEBUG
extension SupervisorCheckInInfo {
    static var previewSample: SupervisorCheckInInfo {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 23, hour: 10, minute: 0)) ?? Date()
        return SupervisorCheckInInfo(
            date: date,
            platform: "Microsoft Teams",
            meetingURL: nil
        )
    }
}

#Preview("Evidence & Feedback States — Dark") {
    let sampleStudent = SupervisionSnapshot.previewSample.assignedStudents[2]
    ScrollView {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            Text("Populated Evidence & Feedback (Live Layout)")
                .font(.headline)
            SupervisorProgressEvidenceCard(
                student: sampleStudent,
                feedbackState: .loaded(sampleStudent.previewFeedback),
                isDemo: false,
                onRetryFeedback: {}
            )

            Text("No Feedback Recorded Yet")
                .font(.headline)
            SupervisorProgressEvidenceCard(
                student: sampleStudent,
                feedbackState: .loaded([]),
                isDemo: false,
                onRetryFeedback: {}
            )

            Text("Feedback Permission Unavailable")
                .font(.headline)
            SupervisorProgressEvidenceCard(
                student: sampleStudent,
                feedbackState: .permissionDenied,
                isDemo: false,
                onRetryFeedback: {}
            )

            Text("Feedback Load Error")
                .font(.headline)
            SupervisorProgressEvidenceCard(
                student: sampleStudent,
                feedbackState: .failed("Network connection lost."),
                isDemo: false,
                onRetryFeedback: {}
            )
        }
        .padding(UfuqTheme.spacing)
        .foregroundStyle(UfuqTheme.ink)
    }
    .background {
        WorkspaceBackground().ignoresSafeArea()
    }
    .preferredColorScheme(.dark)
}

#Preview("Approved Milestones & Empty Check-In — Dark") {
    let sampleStudent = SupervisionSnapshot.previewSample.assignedStudents[2]
    ScrollView {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            Text("Approved milestones")
                .font(.title3.bold())
            SupervisorApprovedMilestonesCard(milestones: sampleStudent.approvedMilestones)

            Text("Next check-in")
                .font(.title3.bold())
            SupervisorNextCheckInCard(checkIn: nil, isDemo: false)
        }
        .padding(UfuqTheme.spacing)
        .foregroundStyle(UfuqTheme.ink)
    }
    .background {
        WorkspaceBackground().ignoresSafeArea()
    }
    .preferredColorScheme(.dark)
}
#endif
