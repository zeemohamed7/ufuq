//
//  SupervisorProgressComponents.swift
//  Ufuq
//
//  Created by Widad Mohamed on 18/12/2026.
//

import SwiftUI
import UfuqModels

// MARK: - Supervision Readable Contrast Helper

enum SupervisionTextStyle {
    static func secondaryInk(for colorScheme: ColorScheme) -> Color {
        UfuqTheme.ink.opacity(colorScheme == .dark ? 0.80 : 0.72)
    }
}

// MARK: - 1. Student Progress Summary Card

struct SupervisorProgressSummaryCard: View {
    let student: AssignedStudentRecord
    let statusColor: Color
    let latestFeedback: SubmissionReviewSummary?
    var timeline: JourneyTimeline? = nil
    var onSelectStage: ((Milestone) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    private var secondaryInk: Color {
        SupervisionTextStyle.secondaryInk(for: colorScheme)
    }

    private var isOverdue: Bool {
        guard let dueAt = student.currentDueAt else { return false }
        let openStatus = student.currentMilestoneStatus == nil
            || student.currentMilestoneStatus == .inProgress
            || student.currentMilestoneStatus == .upcoming
            || student.currentMilestoneStatus == .changesRequested
        return openStatus && dueAt < Date()
    }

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
        UfuqGlassCard {
            HStack(spacing: 14) {
                UserAvatar(userID: student.studentID, name: student.studentLabel, size: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(student.studentLabel).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(student.projectTitle).font(.subheadline).foregroundStyle(secondaryInk)
                }
            }

            SupervisionStatusBadge(text: student.detailStatusLabel, color: statusColor)

            VStack(alignment: .leading, spacing: 4) {
                Text(student.isPlacementComplete ? "Placement complete" : student.currentMilestoneTitle)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                if !student.isPlacementComplete, let dueAt = student.currentDueAt {
                    let formattedDate = dueAt.formatted(date: .abbreviated, time: .omitted)
                    Text(isOverdue ? "Overdue · Due \(formattedDate)" : "Due \(formattedDate)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(
                            isOverdue
                                ? SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme)
                                : secondaryInk
                        )
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let timeline, !timeline.nodes.isEmpty {
                JourneyPlanetarySummary(timeline: timeline, onSelect: onSelectStage)
                Text("\(timeline.approvedCount) of \(timeline.applicableCount) milestones approved")
                    .font(.caption).foregroundStyle(secondaryInk)
            } else {
                CheckpointApprovalProgress(approved: student.approvedMilestonesCount,
                                           applicable: student.applicableMilestonesCount)
            }

            if let summaryNoteText {
                Text(summaryNoteText)
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 2. Evidence & Read-Only Feedback Card

struct SupervisorSubmissionEvidenceCard: View {
    let submission: ProgressSubmissionSummary?
    let feedbackState: SupervisorReviewFeedbackState
    let isDemo: Bool
    let onRetryFeedback: () -> Void
    var onPreviewPDF: (() -> Void)? = nil

    var body: some View {
        UfuqGlassCard {
            if let submission {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Label("Submission", systemImage: "tray.and.arrow.down")
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Text("Revision \(submission.version)")
                        .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(UfuqTheme.action.opacity(0.1), in: Capsule())
                }
                Label(submission.submittedAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                submissionEvidenceContent(submission)
            } else {
                Label("Awaiting evidence", systemImage: "doc.badge.clock")
                    .font(.headline).foregroundStyle(UfuqTheme.action)
                Text("Submitted files and reflections will appear here.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
            feedbackContent
        }
    }

    @ViewBuilder
    private func submissionEvidenceContent(_ submission: ProgressSubmissionSummary) -> some View {
        if !submission.evidenceFiles.isEmpty {
            VStack(spacing: 8) {
                ForEach(submission.evidenceFiles) { file in
                    SupervisorEvidenceFileRow(file: file, fallbackDate: submission.submittedAt,
                                              onPreview: file.shortFileTypeLabel == "PDF" ? onPreviewPDF : nil)
                }
            }
        }
        if submission.imageCount > 0 {
            Label(submission.imageCount == 1 ? "1 attached image" : "\(submission.imageCount) attached images", systemImage: "photo.on.rectangle")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
        if !isDemo {
            let textFields = submission.fieldResponses?.filter { $0.type == .text && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
            if !textFields.isEmpty {
                ForEach(Array(textFields.enumerated()), id: \.offset) { _, field in
                    answer(field.title, text: field.text)
                }
            } else {
                if !submission.completedWork.isEmpty { answer("Work completed", text: submission.completedWork) }
                if !submission.individualContribution.isEmpty { answer("Individual contribution", text: submission.individualContribution) }
                if !submission.nextAction.isEmpty { answer("Next steps", text: submission.nextAction) }
            }
            if let cluster = submission.skillCluster {
                Label(cluster.displayName, systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
            }
            if let reflection = submission.skillReflection, !reflection.isEmpty {
                answer("Skill reflection", text: reflection)
            }
        }
    }

    private func answer(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
            Text(text).font(.subheadline).lineSpacing(3)
                .foregroundStyle(UfuqTheme.ink).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var feedbackContent: some View {
        switch feedbackState {
        case .noSubmission:
            EmptyView()
        case .loading:
            Divider()
            UfuqLoadingView("Loading supervisor feedback…")
        case .loaded:
            Divider()
            Label("Supervisor feedback", systemImage: "bubble.left.and.text.bubble.right")
                .font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            SupervisorFeedbackHistoryContent(feedbackState: feedbackState, onRetry: onRetryFeedback)
        case .permissionDenied:
            Divider()
            Label("Supervisor feedback is unavailable.", systemImage: "lock")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
        case .failed:
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Label("Unable to load feedback", systemImage: "exclamationmark.bubble")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                Button("Retry feedback", action: onRetryFeedback)
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }
    }
}

// MARK: - Shared Evidence File Row & Feedback History

struct SupervisorEvidenceFileRow: View {
    let file: EvidenceFileSummary
    let fallbackDate: Date
    var onPreview: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: file.contentType.hasPrefix("image/") ? "photo" : "doc.text")
                .font(.title3).foregroundStyle(UfuqTheme.action)
                .frame(width: 42, height: 46)
                .background(UfuqTheme.action.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(file.displayTitle).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(file.shortFileTypeLabel) · \(file.formattedByteCount)")
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                if onPreview == nil {
                    Text("Submitted \((file.uploadedAt ?? fallbackDate).formatted(.dateTime.day().month(.abbreviated)))")
                        .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onPreview {
                Button(action: onPreview) {
                    Image(systemName: "eye")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(UfuqTheme.action)
                .accessibilityLabel("Preview \(file.displayTitle)")
            }
        }
        .padding(12)
        .background(UfuqTheme.action.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(UfuqTheme.action.opacity(0.2)) }
        .accessibilityElement(children: .contain)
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
                    .font(.subheadline)
                    .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
            }

            if !review.feedback.isEmpty {
                Text(review.feedback)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !review.requestedChanges.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Requested changes")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))

                    ForEach(Array(review.requestedChanges.enumerated()), id: \.offset) { _, change in
                        Text("• \(change)")
                            .font(.subheadline)
                            .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !review.verifiedSkills.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Verified skills")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SupervisionTextStyle.secondaryInk(for: colorScheme))

                    Text(review.verifiedSkills.map(\.displayName).joined(separator: " · "))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UfuqTheme.action)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - 3. Approved Milestones Card

struct SupervisorApprovedMilestonesCard: View {
    let milestones: [ApprovedMilestoneSummary]
    var timeline: JourneyTimeline? = nil

    var body: some View {
        UfuqGlassCard {
            if milestones.isEmpty {
                Label("No approved Journey stages yet.", systemImage: "sparkles")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(milestones.enumerated()), id: \.element.id) { index, milestone in
                        HStack(spacing: 12) {
                            JourneyPlanetArtwork(asset: planet(for: milestone), phase: Double(index))
                                .frame(width: 40, height: 40)
                                .frame(width: 48)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(milestone.title).font(.subheadline.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(milestone.approvedAt.map { $0.formatted(.dateTime.day().month(.abbreviated).year()) }
                                     ?? "Approval date unavailable")
                                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(UfuqTheme.success).accessibilityHidden(true)
                        }
                        .padding(.vertical, 10)
                        .background(alignment: .leading) {
                            GeometryReader { geometry in
                                if milestones.count > 1 {
                                    Path { path in
                                        path.move(to: CGPoint(x: 24, y: index == 0 ? geometry.size.height / 2 : 0))
                                        path.addLine(to: CGPoint(x: 24, y: index == milestones.count - 1 ? geometry.size.height / 2 : geometry.size.height))
                                    }.stroke(UfuqTheme.action.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func planet(for milestone: ApprovedMilestoneSummary) -> String {
        if let node = timeline?.nodes.first(where: { $0.milestone?.id == milestone.id }) {
            return node.planetAsset
        }
        let assets = ["JourneyLaunch", "JourneyOrbit", "JourneyFirstContact", "JourneyCheckpoint", "JourneyAlignment", "JourneyFinalOrbit", "JourneyLanding"]
        let index = JourneyStage.defaults.firstIndex { $0.workspaceName == milestone.stageName } ?? 0
        return assets[min(index, assets.count - 1)]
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
        UfuqGlassCard {
            if isLoading {
                UfuqLoadingView("Loading upcoming check-in…")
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
                HStack(alignment: .center, spacing: 16) {
                    VStack(spacing: 3) {
                        Text(checkIn.date.formatted(.dateTime.month(.abbreviated)).uppercased())
                            .font(.caption.weight(.semibold))
                        Text(checkIn.date.formatted(.dateTime.day()))
                            .font(.title2.bold()).monospacedDigit()
                    }
                    .foregroundStyle(UfuqTheme.action)
                    .padding(12)
                    .frame(minWidth: 64)
                    .background(UfuqTheme.action.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(checkIn.date.formatted(.dateTime.hour().minute()))
                            .font(.title3.weight(.semibold)).monospacedDigit()
                        Label(checkIn.platform, systemImage: isTeamsCheckIn ? "video" : "mappin.and.ellipse")
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(checkIn.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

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
            .ufuqGlass(radius: UfuqTheme.controlRadius, interactive: true)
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
    private enum FeedbackField { case feedback, change }
    @FocusState private var editingFeedback: FeedbackField?
    @State private var selectedSkills: Set<SkillCluster>?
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
            initialValue: initialDecision == .approved && !initialSelectedSkills.isEmpty ? Set(initialSelectedSkills) : nil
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
        UfuqGlassCard {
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
            selectedSkills = nil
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
            .focused($editingFeedback, equals: .feedback)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editingFeedback = nil }
                }
            }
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
                    .focused($editingFeedback, equals: .change)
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
        SupervisorSkillSelection(selection: $selectedSkills,
            guidance: "Choose skills to verify on approval.")
    }

    // MARK: - Validation & Submission

    private func validateAndAttemptSubmit() {
        guard !isSubmitting else { return }

        let result = SupervisorReviewValidator.validate(
            decision: decision,
            rawFeedback: feedbackText,
            rawRequestedChanges: requestedChanges,
            pendingChangeInput: pendingChangeText,
            selectedSkills: Array(selectedSkills ?? [])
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
                selectedSkills = nil
            } else if selectedSkills != nil {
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
            .ufuqGlass()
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

            switch state {
            case .idle, .loadingHistory, .sending:
                EmptyView()

            case .cooldown(let lastRequestedAt, let nextAvailableAt, let count):
                let secondaryInk = SupervisionTextStyle.secondaryInk(for: colorScheme)
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last sent \(lastRequestedAt.formatted(date: .abbreviated, time: .shortened)) · Reminder \(count) of \(SupervisorProgressUpdateRequestRecord.maxRequestsPerMilestone)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UfuqTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Next available \(nextAvailableAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.subheadline)
                            .foregroundStyle(secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .limitReached(let lastRequestedAt, let count):
                let secondaryInk = SupervisionTextStyle.secondaryInk(for: colorScheme)
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Reminder limit reached (\(count) of \(SupervisorProgressUpdateRequestRecord.maxRequestsPerMilestone))")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UfuqTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Last sent \(lastRequestedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.subheadline)
                            .foregroundStyle(secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .ineligible(let reason):
                let secondaryInk = SupervisionTextStyle.secondaryInk(for: colorScheme)
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .accessibilityHidden(true)

                    Text(reason)
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .unavailable:
                let secondaryInk = SupervisionTextStyle.secondaryInk(for: colorScheme)
                HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                    Image(systemName: "lock.shield")
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)

                    Text("Progress reminders are unavailable right now.")
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)

            case .failed(let message):
                let secondaryInk = SupervisionTextStyle.secondaryInk(for: colorScheme)
                UfuqGlassCard {
                    HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Unable to send reminder")
                                .font(.headline)

                            Text(message)
                                .font(.subheadline)
                                .foregroundStyle(secondaryInk)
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
            SupervisorSubmissionEvidenceCard(
                submission: sampleStudent.latestSubmission,
                feedbackState: .loaded(sampleStudent.previewFeedback),
                isDemo: false,
                onRetryFeedback: {}
            )

            Text("No Feedback Recorded Yet")
                .font(.headline)
            SupervisorSubmissionEvidenceCard(
                submission: sampleStudent.latestSubmission,
                feedbackState: .loaded([]),
                isDemo: false,
                onRetryFeedback: {}
            )

            Text("Feedback Permission Unavailable")
                .font(.headline)
            SupervisorSubmissionEvidenceCard(
                submission: sampleStudent.latestSubmission,
                feedbackState: .permissionDenied,
                isDemo: false,
                onRetryFeedback: {}
            )

            Text("Feedback Load Error")
                .font(.headline)
            SupervisorSubmissionEvidenceCard(
                submission: sampleStudent.latestSubmission,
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
