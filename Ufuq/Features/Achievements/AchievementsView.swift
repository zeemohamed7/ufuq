import SwiftUI
import UfuqModels

/// Horizon progress screen showing the student's employability horizon and 2-column skill grid.
struct AchievementsView: View {
    var initialProfile: StudentProfile? = nil
    var initialSnapshot: HorizonProgressSnapshot? = nil

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var snapshot: HorizonProgressSnapshot?
    @State private var profile: StudentProfile?
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var selectedCompetency: CompetencySummary?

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

    var body: some View {
        WorkspacePage(title: "Skill evidence") {
            headerSection
            navigationShortcuts
            skillsHeader

            if loading && snapshot == nil && initialSnapshot == nil {
                UfuqLoadingView("Loading your horizon…")
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let errorMessage, snapshot == nil && initialSnapshot == nil {
                UfuqCard {
                    Label("Unable to Load Horizon", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(WorkspaceActionStyle())
                }
            } else {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(UfuqTheme.destructive)
                }
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(displaySnapshot.competencies) { summary in
                        skillCard(summary)
                    }
                }
            }
        }
        .refreshable { await load() }
        .task(id: "\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") {
            if let initialProfile, profile == nil { profile = initialProfile }
            if let initialSnapshot, snapshot == nil { snapshot = initialSnapshot }
            await load()
        }
        .skillDetailsModal(item: $selectedCompetency)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Your employability horizon")
                .font(.title2.bold())
                .foregroundStyle(UfuqTheme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(headerSubtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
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
            Text("Built through your project evidence.")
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
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.action)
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

    @MainActor
    private func load() async {
        guard FirebaseBootstrap.status == .ready,
              authentication.role == .student,
              let uid = authentication.account?.id else {
            return
        }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let result = try await FirebaseHorizonService().loadDetailed(
                uid: uid,
                preloadedProfile: profile ?? initialProfile
            )
            guard !Task.isCancelled,
                  authentication.account?.id == uid,
                  authentication.role == .student else { return }
            snapshot = result.snapshot
            if let loadedProfile = result.profile {
                profile = loadedProfile
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}
