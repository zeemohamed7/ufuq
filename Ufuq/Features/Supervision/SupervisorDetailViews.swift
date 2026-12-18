//
//  SupervisorDetailViews.swift
//  Ufuq
//
//  Created by Widad Mohamed on 05/12/2026.
//

import SwiftUI

// MARK: - Shared Moodle Submission Detail View

struct SupervisorMoodleSubmissionView: View {
    let item: SupervisorMoodleItem
    let isDemo: Bool

    @State private var showingUnavailableNotice = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                UfuqCard {
                    Text(item.studentLabel)
                        .font(.title3.bold())

                    Text("\(item.projectTitle) · \(item.stageName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text(isDemo ? "Submitted on Moodle" : item.statusHeadline)
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 2)

                    if !isDemo {
                        Text("\(item.milestoneTitle) · \(item.detailsText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let submission = item.submission {
                    SupervisorSubmissionCard(submission: submission)
                }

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
                    Button {
                        showingUnavailableNotice = true
                    } label: {
                        HStack(spacing: 6) {
                            Text("Open Moodle")
                            Image(systemName: "arrow.up.right")
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))

                    if showingUnavailableNotice {
                        UfuqCard {
                            Label("Moodle Link Unavailable", systemImage: "info.circle")
                                .font(.headline)

                            Text(
                                isDemo
                                    ? "No external Moodle submission URL is configured for this preview record."
                                    : "No external Moodle URL is configured on this milestone record yet."
                            )
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                if !isDemo {
                    UfuqCard {
                        Label("Review Decision Unavailable", systemImage: "lock.shield")
                            .font(.headline)

                        Text("Submitting formal review approvals or change requests requires trusted backend actions and is not enabled on client devices.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Moodle Submission")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Read-Only Student Progress Detail View

struct SupervisorStudentProgressView: View {
    let student: AssignedStudentRecord
    let isDemo: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var feedbackState: SupervisorReviewFeedbackState = .noSubmission
    @State private var showingRequestUnavailable = false
    @State private var feedbackReloadToken = 0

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

                nextCheckInSection
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing * 2)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Student Progress")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: feedbackTaskKey) {
            await loadFeedback()
        }
    }

    private var requestProgressUpdateSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Button {
                showingRequestUnavailable.toggle()
            } label: {
                Text("Request progress update")
            }
            .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))

            if showingRequestUnavailable {
                Text("Sending progress update requests is not available yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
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
#Preview("Moodle Submission — Light") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: SupervisorMoodleItem(queueItem: SupervisionSnapshot.previewSample.queueItems[2]),
            isDemo: true
        )
    }
    .preferredColorScheme(.light)
}

#Preview("Moodle Submission — Dark") {
    NavigationStack {
        SupervisorMoodleSubmissionView(
            item: SupervisorMoodleItem(queueItem: SupervisionSnapshot.previewSample.queueItems[2]),
            isDemo: true
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Student Progress — Dark") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Student Progress — Light") {
    NavigationStack {
        SupervisorStudentProgressView(
            student: SupervisionSnapshot.previewSample.assignedStudents[2],
            isDemo: true
        )
    }
    .preferredColorScheme(.light)
}
#endif
