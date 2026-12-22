//
//  SupervisorDetailViews.swift
//  Ufuq
//
//  Created by Widad Mohamed on 05/12/2026.
//

import SwiftUI
import UfuqModels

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
            WorkspaceBackground()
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
    @State private var expanded = false
    @State private var timeline: JourneyTimeline?
    @State private var failed = false
    @Environment(AuthenticatedSession.self) private var session

    private var statusColor: Color {
        SupervisionToneStyle.color(for: student.statusTone, colorScheme: colorScheme)
    }

    private var status: String {
        guard student.statusLabel == "Overdue", let due = student.currentDueAt else { return student.statusLabel }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: due),
                                            to: calendar.startOfDay(for: .now)).day ?? 0
        return days > 0 ? "Overdue · \(days) \(days == 1 ? "day" : "days")" : "Overdue"
    }

    private var count: String {
        "\(student.approvedMilestonesCount) of \(student.applicableMilestonesCount)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 14) {
                    let initials = student.studentLabel.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
                    Text(String(initials).uppercased()).font(.title3.bold()).foregroundStyle(UfuqTheme.action)
                        .frame(width: 58, height: 58).background(UfuqTheme.accent.opacity(0.22), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(student.studentLabel).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Text(student.projectTitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                checkpoint
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 0) {
                        if !isDemo {
                            ProjectDiscussionCard(projectID: student.projectID, studentID: student.studentID)
                            Divider().padding(.leading, 51)
                            NavigationLink { ProjectFilesView(projectID: student.projectID) } label: {
                                ProjectProgressRow(title: "Shared files", subtitle: "Project PDFs",
                                                   icon: "folder", tint: UfuqTheme.action)
                            }
                            Divider().padding(.leading, 51)
                        }
                        NavigationLink { evidence } label: {
                            ProjectProgressRow(title: "Evidence",
                                subtitle: student.latestSubmission.map { "Submitted revision v\($0.version)" } ?? "Nothing submitted yet",
                                icon: "doc", tint: .indigo)
                        }
                        Divider().padding(.leading, 51)
                        if !isDemo {
                            NavigationLink {
                                ProjectBlockersView(projectID: student.projectID, studentID: student.studentID)
                            } label: {
                                ProjectProgressRow(title: "Project blockers", subtitle: "View reports", icon: "flag", tint: UfuqTheme.gold)
                            }
                            Divider().padding(.leading, 51)
                        }
                        Button { expanded.toggle() } label: {
                            ProjectProgressRow(title: "Milestones", subtitle: "\(count) approved", icon: "text.alignleft",
                                tint: .mint, chevron: expanded ? "chevron.up" : "chevron.down")
                        }.accessibilityValue(expanded ? "Expanded" : "Collapsed")
                        if expanded { milestones }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                    NavigationLink { ReviewsView(isDemo: isDemo) } label: {
                        Label("Open submission reviews", systemImage: "doc.text.magnifyingglass")
                            .frame(minHeight: 44)
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 4)
                }
            }
            .padding(UfuqTheme.spacing).frame(maxWidth: 650, alignment: .leading).frame(maxWidth: .infinity)
        }
        .foregroundStyle(UfuqTheme.ink)
        .background { WorkspaceBackground() }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var checkpoint: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CURRENT CHECKPOINT").font(.caption.bold()).foregroundStyle(.secondary)
            Text(student.currentMilestoneTitle).font(.title2.bold())
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(status).bold().foregroundStyle(statusColor)
                if let due = student.currentDueAt {
                    Text("· Due \(due.formatted(.dateTime.day().month(.abbreviated)))").foregroundStyle(.secondary)
                }
            }.font(.subheadline)
            if student.applicableMilestonesCount > 0 {
                HStack(spacing: 3) {
                    ForEach(0..<student.applicableMilestonesCount, id: \.self) { index in
                        Capsule().fill(index < student.approvedMilestonesCount ? UfuqTheme.action :
                            index == student.approvedMilestonesCount ? statusColor : UfuqTheme.ink.opacity(0.15))
                            .frame(height: 6)
                    }
                }.padding(.top, 8).accessibilityHidden(true)
                Text("\(count) milestones approved").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var evidence: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(student.currentMilestoneTitle).font(.title2.bold())
                if !student.currentInstructions.isEmpty { Text(student.currentInstructions) }
                if let submission = student.latestSubmission {
                    SupervisorSubmissionCard(submission: submission)
                } else {
                    Text("Nothing submitted yet").foregroundStyle(.secondary)
                }
                if let url = student.moodleURL {
                    Link("View evidence on Moodle", destination: url).buttonStyle(UfuqPrimaryButtonStyle())
                }
            }.padding(UfuqTheme.spacing).frame(maxWidth: .infinity, alignment: .leading)
        }.background { WorkspaceBackground() }.navigationTitle("Evidence")
    }

    @ViewBuilder private var milestones: some View {
        if isDemo {
            ForEach(student.approvedMilestones) { item in Text(item.title).padding(.bottom, 12) }
        } else if let timeline {
            if timeline.nodes.isEmpty { Text("No milestones assigned").padding(.bottom, 16) }
            ForEach(timeline.nodes) { node in
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(node.title ?? node.stage.workspaceTitle).font(.subheadline.bold())
                    Text(node.milestone?.stageStatusTitle(dueDate: node.dueDate) ?? "Awaiting assignment")
                    if let date = node.dueDate { Text("Due \(date.formatted(date: .abbreviated, time: .omitted))") }
                    if let date = node.milestone?.approvedAt { Text("Approved \(date.formatted(date: .abbreviated, time: .omitted))") }
                }.font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            }
        } else if failed {
            Button("Couldn’t load milestones. Try again.") { failed = false }.frame(minHeight: 44)
        } else {
            ProgressView().padding().task {
                guard let uid = session.account?.id, session.role == .supervisor else { failed = true; return }
                do {
                    let project = try await FirebaseProjectMessagingService().project(id: student.projectID)
                    let result = try await FirebaseProjectService().journey(project: project, uid: uid,
                        role: .supervisor, studentID: student.studentID)
                    if !Task.isCancelled && session.account?.id == uid { timeline = result }
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
        }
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
#endif
