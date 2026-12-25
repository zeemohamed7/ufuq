import SwiftUI
import UfuqModels

struct AchievementsView: View {
    @Environment(AuthenticatedSession.self) private var session

    var body: some View {
        if session.role == .student, let uid = session.account?.id {
            HorizonView(uid: uid).id(uid)
        } else {
            ContentUnavailableView("Student access required", systemImage: "lock")
        }
    }
}

private struct HorizonView: View {
    let uid: String
    @State private var section = Section.progress
    @State private var records: [Record] = []
    @State private var awards: [EarnedAchievement] = []
    @State private var loading = true
    @State private var failed = false
    @State private var visibleCount = 10
    @State private var requestID = UUID()

    private enum Section: String, CaseIterable {
        case progress = "Progress", skills = "Skills", awards = "Awards"

        var symbol: String {
            switch self {
            case .progress: "flag"
            case .skills: "checkmark.seal"
            case .awards: "medal"
            }
        }
    }

    private struct Record: Identifiable {
        let project: Project
        let timeline: JourneyTimeline
        let updates: [SubmissionUpdate]
        var id: String { project.id }
    }

    var body: some View {
        WorkspacePage(title: "Horizon competencies") {
            UfuqFilterBar(label: "Competency overview", selection: $section, options: Section.allCases,
                          title: { $0.rawValue }, symbol: { $0.symbol })
            if loading {
                UfuqLoadingView("Loading \(section.rawValue.lowercased())…").frame(maxWidth: .infinity)
            } else if failed {
                UfuqGlassCard {
                    Label("Couldn’t load \(section.rawValue.lowercased())", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text("Check your connection and try again.").font(.subheadline).foregroundStyle(.secondary)
                    Button("Try again") { Task { await load() } }.buttonStyle(DirectoryGlassButtonStyle())
                }
            } else {
                switch section {
                case .progress: progress
                case .skills: skills
                case .awards: awardList
                }
            }
        }
        .task(id: section) {
            visibleCount = 10
            await load()
        }
        .refreshable { await load() }
    }

    @ViewBuilder private var progress: some View {
        if records.isEmpty {
            ContentUnavailableView("No projects yet", systemImage: "folder",
                description: Text("Your milestone progress will appear here once you join a project."))
        } else {
            LazyVStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(records.prefix(visibleCount)) { record in
                    UfuqGlassCard {
                        let timeline = record.timeline
                        let completed = record.project.status == .completed
                        SupervisionStatusBadge(text: completed ? "Completed" : "Active",
                                               color: completed ? .green : UfuqTheme.action)
                        Text(record.project.title).font(.headline)
                        if !timeline.nodes.isEmpty {
                            JourneyPlanetarySummary(timeline: timeline).accessibilityHidden(true)
                            CheckpointApprovalProgress(approved: timeline.approvedCount, applicable: timeline.applicableCount)
                        } else {
                            Text("No milestones assigned yet").foregroundStyle(.secondary)
                        }
                        ForEach(timeline.milestones.filter { $0.status == .approved }) { milestone in
                            Divider()
                            HStack {
                                Label(timeline.title(for: milestone.stage) ?? milestone.stage.workspaceTitle,
                                      systemImage: "checkmark.circle")
                                Spacer()
                                if let date = milestone.approvedAt {
                                    Text(date, style: .date).foregroundStyle(.secondary)
                                }
                            }
                            .font(.subheadline)
                        }
                        NavigationLink { feedback(record) } label: {
                            Label("Updates & feedback", systemImage: "text.bubble")
                        }
                        .buttonStyle(DirectoryGlassButtonStyle())
                    }
                }
                pagination(records.count)
            }
        }
    }

    @ViewBuilder private var skills: some View {
        let verified = SkillCluster.allCases.filter { skill in
            records.contains { record in
                record.updates.contains { $0.review?.verifiedSkills.contains(skill) == true }
            }
        }
        if verified.isEmpty {
            ContentUnavailableView("No verified skills yet", systemImage: "checkmark.seal",
                description: Text("Skills verified by a supervisor in a submission review will appear here."))
        } else {
            ForEach(verified, id: \.self) { skill in
                UfuqManagementList(title: skill.displayName.uppercased()) {
                    let sources = records.filter { record in
                        record.updates.contains { $0.review?.verifiedSkills.contains(skill) == true }
                    }
                    ForEach(sources) { record in
                        if record.id != sources.first?.id { UfuqManagementDivider() }
                        NavigationLink { feedback(record) } label: {
                            UfuqManagementRow(title: record.project.title, symbol: "checkmark.seal",
                                              color: .green, subtitle: "View supervisor feedback")
                        }
                    }
                }
            }
        }
    }

    private func feedback(_ record: Record) -> some View {
        ProjectFeedbackView(project: record.project, studentID: uid, studentName: nil,
                            milestones: record.timeline.milestones)
    }

    @ViewBuilder private var awardList: some View {
        if awards.isEmpty {
            ContentUnavailableView("No awards yet", systemImage: "medal",
                description: Text("Awards will appear here when they’re issued."))
        } else {
            LazyVStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(awards.prefix(visibleCount)) { award in
                    UfuqGlassCard {
                        Label(award.kind.title, systemImage: "medal.fill")
                            .font(.headline).foregroundStyle(UfuqTheme.action)
                        Text("Awarded \(award.awardedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                pagination(awards.count)
            }
        }
    }

    @ViewBuilder private func pagination(_ count: Int) -> some View {
        if count > 10 {
            UfuqPaginationControl(visibleCount: $visibleCount, total: count, pageSize: 10)
        }
    }

    @MainActor private func load() async {
        let request = UUID()
        let selected = section
        requestID = request
        loading = true
        failed = false
        defer { if requestID == request { loading = false } }
        let service = FirebaseProjectService()
        do {
            if selected == .awards {
                let result = try await service.achievements(uid: uid)
                guard request == requestID, selected == section, !Task.isCancelled else { return }
                awards = result
            } else {
                let projects = try await service.projects(uid: uid, role: .student)
                var result: [Record] = []
                for project in projects where project.status != .cancelled {
                    try Task.checkCancellation()
                    let timeline = try await service.journey(project: project, uid: uid, role: .student)
                    let updates = selected == .skills ? try await service.submissionUpdates(
                        projectID: project.id, studentID: uid, milestones: timeline.milestones) : []
                    result.append(Record(project: project, timeline: timeline, updates: updates))
                }
                guard request == requestID, selected == section, !Task.isCancelled else { return }
                records = result
            }
        } catch {
            if requestID == request && !Task.isCancelled { failed = true }
        }
    }
}

private extension AchievementKind {
    var title: String {
        switch self {
        case .firstProjectCompleted: "First project completed"
        case .researchContributor: "Research contributor"
        case .industryExperience: "Industry experience"
        case .teamCollaborator: "Team collaborator"
        case .milestoneMaster: "Milestone master"
        }
    }
}
