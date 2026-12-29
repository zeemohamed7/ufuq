import SwiftUI
import UfuqModels

struct AchievementsView: View {
    var initialProfile: StudentProfile? = nil
    var initialSnapshot: HorizonProgressSnapshot? = nil
    @Environment(AuthenticatedSession.self) private var session

    var body: some View {
        if session.role == .student, let uid = session.account?.id {
            HorizonView(uid: uid, initialProfile: initialProfile, initialSnapshot: initialSnapshot).id(uid)
        } else {
            ContentUnavailableView("Student access required", systemImage: "lock")
        }
    }
}

private struct HorizonView: View {
    let uid: String
    let initialProfile: StudentProfile?
    let initialSnapshot: HorizonProgressSnapshot?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedCompetency: CompetencySummary?
    @State private var snapshot: HorizonProgressSnapshot?
    @State private var profile: StudentProfile?
    @State private var section = Section.progress
    @State private var records: [Record] = []
    @State private var awards: [HorizonAward] = []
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
        var id: String { project.id }
    }

    var body: some View {
        WorkspacePage(title: "Horizon competencies") {
            UfuqFilterBar(label: "Competency overview", selection: $section, options: Section.allCases,
                          title: { $0.rawValue }, symbol: { $0.symbol })
            if section == .skills && (snapshot != nil || initialSnapshot != nil) {
                if failed {
                    Text("Couldn’t refresh skills. Pull down to retry.").foregroundStyle(.secondary)
                }
                skills
            } else if loading {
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
        .skillDetailsModal(item: $selectedCompetency)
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
                                               color: .green)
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

    private var displaySnapshot: HorizonProgressSnapshot {
        snapshot ?? initialSnapshot ?? .empty
    }

    private var activeProfile: StudentProfile? {
        profile ?? initialProfile
    }

    private var headerSubtitle: String {
        let programme = activeProfile?.programme.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let prefix = programme.isEmpty ? "Bahrain Polytechnic" : programme
        return "\(prefix) · \(displaySnapshot.totalCompetenciesCount) employability skills"
    }

    private var gridColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: count)
    }

    @ViewBuilder private var skills: some View {
        headerSection
        navigationShortcuts
        skillsHeader
        LazyVGrid(columns: gridColumns, spacing: 12) {
            ForEach(displaySnapshot.competencies) { summary in
                skillCard(summary)
            }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Your employability horizon")
                .font(.title2.bold())
                .foregroundStyle(UfuqTheme.ink)
                .accessibilityAddTraits(.isHeader)

        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var navigationShortcuts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                constellationsLink
                evidenceLogLink
            }
            VStack(alignment: .leading, spacing: 10) {
                constellationsLink
                evidenceLogLink
            }
        }
    }

    private var constellationsLink: some View {
        NavigationLink {
            SkillConstellationsView(snapshot: displaySnapshot)
        } label: {
            shortcutPill(
                title: "Skill constellations",
                detail: "\(displaySnapshot.verifiedCompetencyCount)/\(displaySnapshot.totalCompetenciesCount) verified",
                symbol: "sparkles"
            )
        }
        .buttonStyle(.plain)
    }

    private var evidenceLogLink: some View {
        NavigationLink {
            SkillEvidenceListView(snapshot: displaySnapshot)
        } label: {
            shortcutPill(
                title: "Evidence log",
                detail: "\(displaySnapshot.allEvidence.count)",
                symbol: "checkmark.seal"
            )
        }
        .buttonStyle(.plain)
    }

    private func shortcutPill(title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.ink)
            Text(detail)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var skillsHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Employability skills")
                .font(.title3.bold())
                .foregroundStyle(UfuqTheme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Verified by your supervisor during reviews and meetings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private func skillCard(_ summary: CompetencySummary) -> some View {
        Button {
            presentSkillDetails(summary, into: $selectedCompetency)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    SkillConstellationEmblem(skill: summary.skill, size: 46)
                    Spacer(minLength: 4)
                    if summary.verifiedCount > 0 {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
                            .padding(6)
                            .background(UfuqTheme.action.opacity(0.14), in: Circle())
                            .accessibilityHidden(true)
                    }
                }

                Text(summary.skill.horizonTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.horizonHeadline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 4) {
                        Text(summary.evidenceCountText)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 168, maxHeight: .infinity, alignment: .topLeading)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(summary.skill.horizonTitle), \(summary.horizonHeadline), \(summary.evidenceCountText)")
        .accessibilityHint("Opens skill details")
    }

    private func feedback(_ record: Record) -> some View {
        ProjectFeedbackView(project: record.project, studentID: uid, studentName: nil,
                            milestones: record.timeline.milestones)
    }

    @ViewBuilder private var awardList: some View {
        if awards.isEmpty {
            ContentUnavailableView("No awards yet", systemImage: "medal",
                description: Text("Earn awards through approved milestones and completed projects."))
        } else {
            LazyVStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(awards.prefix(visibleCount)) { award in
                    UfuqGlassCard {
                        Label(award.kind.title, systemImage: "medal.fill")
                            .font(.headline).foregroundStyle(UfuqTheme.action)
                        if let record = records.first(where: { $0.id == award.projectID }) {
                            Text(record.project.title).font(.subheadline)
                        }
                        if let date = award.date {
                            Text("Awarded \(date.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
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
            if selected == .skills {
                let result = try await FirebaseHorizonService().loadDetailed(
                    uid: uid, preloadedProfile: profile ?? initialProfile)
                guard request == requestID, selected == section, !Task.isCancelled else { return }
                snapshot = result.snapshot
                profile = result.profile
            } else {
                let projects = try await service.projects(uid: uid, role: .student)
                var result: [Record] = []
                for project in projects where project.status != .cancelled {
                    try Task.checkCancellation()
                    let timeline = try await service.journey(project: project, uid: uid, role: .student)
                    result.append(Record(project: project, timeline: timeline))
                }
                guard request == requestID, selected == section, !Task.isCancelled else { return }
                if selected == .awards {
                    let issued = try await service.achievements(uid: uid)
                    guard request == requestID, selected == section, !Task.isCancelled else { return }
                    awards = HorizonAward.earned(studentID: uid, issued: issued,
                        journeys: result.map { ($0.project, $0.timeline) })
                }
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
