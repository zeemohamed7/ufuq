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
    @State private var section = Section.skills
    @State private var records: [Record] = []
    @State private var awards: [HorizonAward] = []
    @State private var loading = true
    @State private var failed = false
    @State private var visibleCount = 10
    @State private var requestID = UUID()

    private struct Record: Identifiable {
        let project: Project
        let timeline: JourneyTimeline
        var id: String { project.id }
    }

    private enum Section: String, CaseIterable {
        case skills = "Skills", awards = "Awards"

        var symbol: String {
            switch self {
            case .skills: "checkmark.seal"
            case .awards: "medal"
            }
        }
    }

    var body: some View {
        WorkspacePage(title: "Horizon competencies") {
            UfuqFilterBar(label: "Competency overview", selection: $section, options: Section.allCases,
                          title: { $0.rawValue }, symbol: { $0.symbol })
            if section == .skills && (snapshot != nil || initialSnapshot != nil) {
                if failed {
                    Text("Couldn’t refresh skills. Pull down to retry.").foregroundStyle(UfuqTheme.secondaryText)
                }
                skills
            } else if loading {
                UfuqPageLoadingView("Loading \(section.rawValue.lowercased())…").frame(maxWidth: .infinity)
            } else if failed {
                UfuqGlassCard {
                    Label("Couldn’t load \(section.rawValue.lowercased())", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text("Check your connection and try again.").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    Button("Try again") { Task { await load() } }.buttonStyle(DirectoryGlassButtonStyle())
                }
            } else {
                switch section {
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

    private var displaySnapshot: HorizonProgressSnapshot {
        snapshot ?? initialSnapshot ?? .empty
    }

    private var gridColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: count)
    }

    @ViewBuilder private var skills: some View {
        evidenceLogLink
        skillsHeader
        LazyVGrid(columns: gridColumns, spacing: 12) {
            ForEach(displaySnapshot.competencies) { summary in
                skillCard(summary)
            }
        }
    }

    private var evidenceLogLink: some View {
        NavigationLink {
            SkillEvidenceListView(snapshot: displaySnapshot)
        } label: {
            HStack(spacing: 8) {
                Label("Evidence log", systemImage: "checkmark.seal")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.ink)
                    .tint(UfuqTheme.action)
                Spacer(minLength: 0)
                Text("\(displaySnapshot.allEvidence.count)")
                    .font(.subheadline.monospacedDigit())
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(UfuqTheme.secondaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .ufuqGlass(radius: 16, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var skillsHeader: some View {
        let title = Text("Employability skills")
            .font(.title3.bold())
            .foregroundStyle(UfuqTheme.ink)
            .accessibilityAddTraits(.isHeader)
        let count = Text("\(displaySnapshot.verifiedCompetencyCount)/\(displaySnapshot.totalCompetenciesCount) verified")
            .font(.caption.weight(.semibold))
            .foregroundStyle(UfuqTheme.action)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(UfuqTheme.action.opacity(0.12), in: Capsule())

        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    title
                    Spacer(minLength: 0)
                    count
                }
                VStack(alignment: .leading, spacing: 6) {
                    title
                    count
                }
            }
            Text("Verified by your supervisor during reviews and meetings.")
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
        }
        .padding(.top, 4)
    }

    private func skillCard(_ summary: CompetencySummary) -> some View {
        let earned = summary.verifiedCount > 0
        return Button {
            presentSkillDetails(summary, into: $selectedCompetency)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    SkillConstellationEmblem(skill: summary.skill, size: 46)
                        .opacity(earned ? 1 : 0.5)
                        .revealReward(earned ? "skill.\(uid).\(summary.skill.rawValue)" : nil)
                    Spacer(minLength: 4)
                    if earned {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(UfuqTheme.onAction)
                            .padding(6)
                            .background(UfuqTheme.action, in: Circle())
                            .accessibilityHidden(true)
                    }
                }

                Text(summary.skill.horizonTitle)
                    .font(.subheadline.weight(earned ? .bold : .medium))
                    .foregroundStyle(earned ? UfuqTheme.action : UfuqTheme.secondaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.horizonHeadline)
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 4) {
                        Text(summary.evidenceCountText)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.caption.weight(earned ? .bold : .medium))
                    .foregroundStyle(earned ? UfuqTheme.action : UfuqTheme.secondaryText)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 168, maxHeight: .infinity, alignment: .topLeading)
            .glassControl(selected: earned, radius: 20)
            .grayscale(earned ? 0 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(summary.skill.horizonTitle), \(summary.horizonHeadline), \(summary.evidenceCountText)")
        .accessibilityHint("Opens skill details")
    }

    @ViewBuilder private var awardList: some View {
        if awards.isEmpty {
            ContentUnavailableView("No awards yet", systemImage: "medal",
                description: Text("Earn awards through approved milestones and completed projects."))
        } else {
            VStack(spacing: UfuqTheme.contentSpacing) {
                HorizonAwardsPassport(uid: uid, awards: Array(awards.prefix(visibleCount)),
                    projectTitles: Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.project.title) }))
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

extension AchievementKind {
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
