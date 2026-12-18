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

    @State private var showingTeamsUnavailable = false

    var body: some View {
        UfuqCard {
            if let checkIn {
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
                } else {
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
                Text("Meeting information is not available yet.")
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
        UfuqSupervisionBackground().ignoresSafeArea()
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
        UfuqSupervisionBackground().ignoresSafeArea()
    }
    .preferredColorScheme(.dark)
}
#endif
