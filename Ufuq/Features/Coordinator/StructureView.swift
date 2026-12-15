//
//  StructureView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 12/12/2026.
//

import SwiftUI
import UfuqModels

struct StructureView: View {
    enum VersionTab: String, CaseIterable, Identifiable {
        case published
        case draft

        var id: String { rawValue }
    }

    enum PreviewMode {
        case none
        case draftPopulated
        case publishedPopulated
        case noPublishedVersion
    }

    private let previewMode: PreviewMode

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var selectedTab: VersionTab
    @State private var snapshot: CoordinatorStructureSnapshot?
    @State private var draftStages: [JourneyStageDefinition] = []
    @State private var hasLocalEdits = false
    @State private var lastSavedAt: Date?

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isSavingDraft = false
    @State private var saveStatusMessage: String?

    @State private var editingStagePayload: StructureStageEditorPayload?
    @State private var isShowingPublishReview = false
    @State private var showingDraftSavedOverlay = false
    @State private var showingPublishedOverlay = false

    init(
        previewMode: PreviewMode = .none,
        initialTab: VersionTab = .draft
    ) {
        self.previewMode = previewMode
        let resolvedTab: VersionTab = switch previewMode {
        case .publishedPopulated:
            .published
        case .draftPopulated, .noPublishedVersion:
            .draft
        case .none:
            initialTab
        }
        self._selectedTab = State(initialValue: resolvedTab)
    }

    // MARK: - Derived Properties

    private var isPreview: Bool {
        previewMode != .none
    }

    private var publishedTemplate: JourneyTemplate? {
        snapshot?.publishedTemplate
    }

    private var draftVersion: Int {
        snapshot?.draftVersion ?? 1
    }

    private var activeStagesForCurrentTab: [JourneyStageDefinition] {
        switch selectedTab {
        case .published:
            return publishedTemplate?.stages ?? []
        case .draft:
            return draftStages
        }
    }

    private var displayedStageCount: Int {
        switch selectedTab {
        case .published:
            if let count = publishedTemplate?.stages.count, count > 0 {
                return count
            }
            return draftStages.isEmpty ? 7 : draftStages.count
        case .draft:
            return draftStages.isEmpty ? 7 : draftStages.count
        }
    }

    private var diff: CoordinatorStructureDiff {
        CoordinatorStructureDiff.compute(
            publishedTemplate: publishedTemplate,
            draftStages: draftStages
        )
    }

    private var publishedBaselineByStage: [JourneyStage: JourneyStageDefinition] {
        guard let stages = publishedTemplate?.stages else { return [:] }
        return Dictionary(
            stages.map { ($0.stage, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isPreview)-\(CoordinatorRefreshCenter.shared.revision)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                headerSection

                if isLoading && snapshot == nil {
                    loadingCard
                } else if let errorMessage, snapshot == nil {
                    errorCard(errorMessage)
                } else if let snapshot {
                    if snapshot.primaryCohortID == nil && snapshot.grantedCohortIDs.isEmpty && snapshot.publishedTemplate == nil {
                        noCohortAccessCard
                    } else {
                        versionSelector

                        if !snapshot.warnings.isEmpty {
                            warningsBanner(snapshot.warnings)
                        }

                        switch selectedTab {
                        case .published:
                            publishedModeContent
                        case .draft:
                            draftModeContent
                        }
                    }
                }
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing * 2)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("CLP structure")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isShowingPublishReview) {
            StructurePublishReviewView(
                cohortID: snapshot?.primaryCohortID,
                publishedTemplate: publishedTemplate,
                draftStages: draftStages,
                diff: diff,
                onPublished: { _ in
                    hasLocalEdits = false
                    showingPublishedOverlay = true
                    Task { await load(resetLocalEdits: true) }
                }
            )
        }
        .task(id: sessionTaskKey) {
            await load(resetLocalEdits: false)
        }
        .refreshable {
            await load(resetLocalEdits: false)
        }
        .sheet(item: $editingStagePayload) { payload in
            StructureStageEditorSheet(
                payload: payload,
                onApply: { updated in
                    guard payload.isEditable, draftStages.indices.contains(payload.index) else { return }
                    draftStages[payload.index] = updated
                    hasLocalEdits = true
                    saveStatusMessage = nil
                },
                onMoveUp: payload.isEditable && payload.index > 0 ? {
                    moveDraftStage(from: payload.index, to: payload.index - 1)
                } : nil,
                onMoveDown: payload.isEditable && payload.index < draftStages.count - 1 ? {
                    moveDraftStage(from: payload.index, to: payload.index + 1)
                } : nil
            )
        }
        .overlay {
            if showingDraftSavedOverlay {
                DraftSavedConfirmationOverlay {
                    showingDraftSavedOverlay = false
                }
            } else if showingPublishedOverlay {
                StructurePublishedConfirmationOverlay {
                    showingPublishedOverlay = false
                    selectedTab = .published
                }
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("CLP structure")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            Text(headerSubtitleText)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if isPreview {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
        }
    }

    private var headerSubtitleText: String {
        if let snapshot {
            return snapshot.headerSubtitle(stageCount: displayedStageCount)
        }
        if isLoading {
            return "Loading cohort milestone structure…"
        }
        return "Assigned cohort · CLP milestone structure"
    }

    // MARK: - Version Selector

    private var versionSelector: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 4) {
                    versionPill(.published, title: publishedSelectorLabel)
                    versionPill(.draft, title: "Draft · v\(draftVersion)")
                }
            } else {
                HStack(spacing: 4) {
                    versionPill(.published, title: publishedSelectorLabel)
                    versionPill(.draft, title: "Draft · v\(draftVersion)")
                }
            }
        }
        .padding(4)
        .background(
            UfuqTheme.surface,
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var publishedSelectorLabel: String {
        if let version = publishedTemplate?.version {
            return "Published · v\(version)"
        }
        return "Published · None"
    }

    private func versionPill(_ tab: VersionTab, title: String) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
            saveStatusMessage = nil
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .bold : .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(isSelected ? UfuqTheme.action : UfuqTheme.ink.opacity(0.82))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(UfuqTheme.action.opacity(colorScheme == .dark ? 0.22 : 0.14))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Published Mode Content (Read-Only & Immutable)

    @ViewBuilder
    private var publishedModeContent: some View {
        if let template = publishedTemplate {
            publishedStatusCard(for: template)

            orderedStagesSection(
                stages: template.stages,
                isEditable: false
            )
        } else {
            UfuqCard {
                ContentUnavailableView(
                    "No published CLP structure",
                    systemImage: "list.bullet.indent",
                    description: Text("No published journey template was found in Firestore for this cohort yet. Prepare Draft · v\(draftVersion) to define the ordered stages.")
                )

                Button {
                    selectedTab = .draft
                } label: {
                    Text("Open Draft · v\(draftVersion)")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
            }
        }
    }

    private func publishedStatusCard(for template: JourneyTemplate) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Published template")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Text(publishedStatusSummary(for: template))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(UfuqTheme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(UfuqTheme.accent.opacity(colorScheme == .dark ? 0.12 : 0.14))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(UfuqTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.30), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func publishedStatusSummary(for template: JourneyTemplate) -> String {
        if let publishedAt = template.publishedAt {
            let formatted = publishedAt.formatted(.dateTime.day().month(.abbreviated).year())
            return "Version \(template.version) was published on \(formatted) and is immutable. Switch to Draft · v\(draftVersion) to prepare updates without altering existing student milestones."
        }
        return "Version \(template.version) is active and read-only. Switch to Draft · v\(draftVersion) to prepare updates for new journeys."
    }

    // MARK: - Draft Mode Content

    @ViewBuilder
    private var draftModeContent: some View {
        draftChangesCard

        orderedStagesSection(
            stages: draftStages,
            isEditable: true
        )

        publicationReviewCard

        Text(lastSavedStatusLine)
            .font(.caption)
            .foregroundStyle(.secondary)

        if let saveStatusMessage {
            UfuqCard {
                Label("Draft storage unavailable", systemImage: "lock.shield")
                    .font(.headline)

                Text(saveStatusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }

        VStack(spacing: UfuqTheme.contentSpacing) {
            Button {
                saveStatusMessage = nil
                isShowingPublishReview = true
            } label: {
                Text("Review & publish version \(draftVersion)")
            }
            .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
            .disabled(draftStages.isEmpty || isSavingDraft)

            Button {
                Task { await saveDraft() }
            } label: {
                if isSavingDraft {
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        ProgressView()
                        Text("Saving draft…")
                    }
                } else {
                    Text("Save draft")
                }
            }
            .buttonStyle(CoordinatorStructureSecondaryButtonStyle())
            .disabled(draftStages.isEmpty || isSavingDraft)
        }
    }

    private var draftChangesCard: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            HStack(alignment: .firstTextBaseline) {
                Text("Draft changes")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: UfuqTheme.compactSpacing)

                if hasLocalEdits, publishedTemplate != nil {
                    Button("Reset draft") {
                        resetDraftToPublishedBaseline()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                }
            }

            Text(diff.draftChangesCardSummary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(UfuqTheme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(UfuqTheme.accent.opacity(colorScheme == .dark ? 0.14 : 0.18))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(UfuqTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.34), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var publicationReviewCard: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Publication review")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Text(diff.publicationReviewCardSummary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(UfuqTheme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(UfuqTheme.gold.opacity(colorScheme == .dark ? 0.13 : 0.18))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(UfuqTheme.gold.opacity(colorScheme == .dark ? 0.30 : 0.42), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var lastSavedStatusLine: String {
        if let lastSavedAt {
            let datePart = lastSavedAt.formatted(.dateTime.day().month(.abbreviated))
            let timePart = lastSavedAt.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            return "Draft last saved \(datePart), \(timePart). Publishing is a separate action after review."
        }
        if hasLocalEdits {
            return "Unsaved draft changes in this session. Publishing is a separate action after review."
        }
        return "Draft not saved yet. Publishing is a separate action after review."
    }

    // MARK: - Ordered Stages List

    private func orderedStagesSection(
        stages: [JourneyStageDefinition],
        isEditable: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ordered stages")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)

                Text("Supervisors review and approve submissions in Moodle.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(stages.enumerated()), id: \.offset) { index, stageDef in
                    if index > 0 {
                        Divider()
                            .overlay(UfuqTheme.border)
                    }

                    stageRow(
                        index: index,
                        totalCount: stages.count,
                        stageDef: stageDef,
                        isEditable: isEditable
                    )
                }
            }
        }
    }

    private func stageRow(
        index: Int,
        totalCount: Int,
        stageDef: JourneyStageDefinition,
        isEditable: Bool
    ) -> some View {
        let isHighlighted = isEditable
            && publishedTemplate != nil
            && diff.modifiedStages.contains(stageDef.stage)

        return HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            Button {
                openStageSheet(index: index, totalCount: totalCount, stageDef: stageDef, isEditable: isEditable)
            } label: {
                HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
                    stageNumberBadge(number: index + 1, isHighlighted: isHighlighted)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(stageDef.stage.structureTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.ink)
                            .multilineTextAlignment(.leading)

                        Text(stageSubtitle(for: stageDef))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(index + 1). \(stageDef.stage.structureTitle), \(stageSubtitle(for: stageDef))\(isHighlighted ? ", modified in draft" : "")")
            .accessibilityHint(isEditable ? "Opens stage guidance editor" : "Opens read-only stage details")

            if isEditable {
                stageReorderMenu(index: index, totalCount: totalCount, stageDef: stageDef)
            }
        }
    }

    private func stageNumberBadge(number: Int, isHighlighted: Bool) -> some View {
        Text("\(number)")
            .font(.caption.weight(isHighlighted ? .bold : .semibold))
            .foregroundStyle(isHighlighted ? UfuqTheme.action : .secondary)
            .frame(width: 30, height: 30)
            .background {
                Circle()
                    .fill(
                        isHighlighted
                            ? UfuqTheme.action.opacity(colorScheme == .dark ? 0.26 : 0.16)
                            : UfuqTheme.surface
                    )
            }
            .overlay {
                Circle()
                    .strokeBorder(
                        isHighlighted ? UfuqTheme.action.opacity(0.48) : UfuqTheme.border,
                        lineWidth: 1
                    )
            }
            .accessibilityHidden(true)
    }

    private func stageReorderMenu(
        index: Int,
        totalCount: Int,
        stageDef: JourneyStageDefinition
    ) -> some View {
        Menu {
            Button {
                openStageSheet(index: index, totalCount: totalCount, stageDef: stageDef, isEditable: true)
            } label: {
                Label("Edit stage guidance", systemImage: "pencil")
            }

            if index > 0 {
                Button {
                    moveDraftStage(from: index, to: index - 1)
                } label: {
                    Label("Move earlier", systemImage: "arrow.up")
                }
            }

            if index < totalCount - 1 {
                Button {
                    moveDraftStage(from: index, to: index + 1)
                } label: {
                    Label("Move later", systemImage: "arrow.down")
                }
            }

            if let baseline = publishedBaselineByStage[stageDef.stage],
               !stageDef.hasSameContent(as: baseline) {
                Divider()
                Button {
                    draftStages[index] = baseline
                    recomputeHasLocalEdits()
                    saveStatusMessage = nil
                } label: {
                    Label("Restore published stage", systemImage: "arrow.counterclockwise")
                }
            }
        } label: {
            Image(systemName: "circle.grid.2x3.fill")
                .font(.caption)
                .rotationEffect(.degrees(90))
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Stage options and ordering for \(stageDef.stage.structureTitle)")
    }

    private func stageSubtitle(for stageDef: JourneyStageDefinition) -> String {
        let base = "\(stageDef.stage.structureStageName) · \(stageDef.structureScheduleLabel)"
        if let dueAt = snapshot?.stageDueDates[stageDef.stage] {
            return "\(base) · Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))"
        }
        return base
    }

    // MARK: - Supporting State Cards

    private var loadingCard: some View {
        UfuqCard {
            HStack(spacing: UfuqTheme.contentSpacing) {
                ProgressView()
                Text("Loading CLP structure…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        UfuqCard {
            Label("Unable to load CLP structure", systemImage: "exclamationmark.triangle")
                .font(.headline)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button("Try again") {
                Task { await load(resetLocalEdits: false) }
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
        }
    }

    private var noCohortAccessCard: some View {
        UfuqCard {
            ContentUnavailableView(
                "No cohort assignments yet",
                systemImage: "list.bullet.indent",
                description: Text("No cohort access grants or coordinator project assignments were found for your account.")
            )
        }
    }

    private func warningsBanner(_ warnings: [String]) -> some View {
        UfuqCard {
            Label("Some template details could not be verified", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))

            ForEach(warnings, id: \.self) { warning in
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Editing & Data Actions

    private func openStageSheet(
        index: Int,
        totalCount: Int,
        stageDef: JourneyStageDefinition,
        isEditable: Bool
    ) {
        editingStagePayload = StructureStageEditorPayload(
            id: "\(isEditable ? "draft" : "pub")-\(index)-\(stageDef.stage.rawValue)",
            index: index,
            totalCount: totalCount,
            stageDefinition: stageDef,
            publishedBaseline: publishedBaselineByStage[stageDef.stage],
            dueAt: snapshot?.stageDueDates[stageDef.stage],
            isEditable: isEditable
        )
    }

    private func moveDraftStage(from sourceIndex: Int, to destinationIndex: Int) {
        guard draftStages.indices.contains(sourceIndex),
              draftStages.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return
        }
        let item = draftStages.remove(at: sourceIndex)
        draftStages.insert(item, at: destinationIndex)
        recomputeHasLocalEdits()
        saveStatusMessage = nil
    }

    private func resetDraftToPublishedBaseline() {
        if let publishedStages = publishedTemplate?.stages, !publishedStages.isEmpty {
            draftStages = publishedStages
        } else {
            draftStages = JourneyStageDefinition.canonicalSevenStages
        }
        hasLocalEdits = false
        saveStatusMessage = nil
    }

    private func recomputeHasLocalEdits() {
        guard let baseline = publishedTemplate?.stages else {
            hasLocalEdits = true
            return
        }
        let matchesOrder = baseline.map(\.stage) == draftStages.map(\.stage)
        let matchesContent = baseline.count == draftStages.count
            && zip(baseline, draftStages).allSatisfy { $0.hasSameContent(as: $1) }
        hasLocalEdits = !(matchesOrder && matchesContent)
    }

    @MainActor
    private func saveDraft() async {
        guard !isSavingDraft else { return }
        isSavingDraft = true
        saveStatusMessage = nil
        defer { isSavingDraft = false }

        do {
            let savedDate = try await CoordinatorStructureService().saveDraft(
                cohortID: snapshot?.primaryCohortID,
                draftVersion: draftVersion,
                stages: draftStages
            )
            lastSavedAt = savedDate
            showingDraftSavedOverlay = true
        } catch {
            saveStatusMessage = error.localizedDescription
        }
    }

    @MainActor
    private func load(resetLocalEdits: Bool) async {
        #if DEBUG
        switch previewMode {
        case .draftPopulated, .publishedPopulated:
            let sample = CoordinatorStructureSnapshot.previewPopulated
            snapshot = sample
            draftStages = sample.initialDraftStages
            lastSavedAt = sample.lastSavedAt
            hasLocalEdits = true
            errorMessage = nil
            return
        case .noPublishedVersion:
            let sample = CoordinatorStructureSnapshot.previewNoPublishedTemplate
            snapshot = sample
            draftStages = sample.initialDraftStages
            lastSavedAt = nil
            hasLocalEdits = false
            errorMessage = nil
            return
        case .none:
            break
        }
        #endif

        guard let uid = authentication.account?.id,
              authentication.role == .coordinator else {
            snapshot = nil
            draftStages = []
            hasLocalEdits = false
            lastSavedAt = nil
            errorMessage = nil
            isLoading = false
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loaded = try await CoordinatorStructureService().fetchSnapshot(uid: uid)
            let previousTemplateVersion = snapshot?.publishedTemplate?.version
            snapshot = loaded
            if resetLocalEdits || !hasLocalEdits || draftStages.isEmpty || previousTemplateVersion != loaded.publishedTemplate?.version {
                draftStages = loaded.initialDraftStages
                hasLocalEdits = false
                lastSavedAt = loaded.lastSavedAt
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("CLP Structure (Draft) — Dark") {
    NavigationStack {
        StructureView(previewMode: .draftPopulated, initialTab: .draft)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("CLP Structure (Draft) — Light") {
    NavigationStack {
        StructureView(previewMode: .draftPopulated, initialTab: .draft)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("CLP Structure (Published) — Dark") {
    NavigationStack {
        StructureView(previewMode: .publishedPopulated, initialTab: .published)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("CLP Structure (Published) — Light") {
    NavigationStack {
        StructureView(previewMode: .publishedPopulated, initialTab: .published)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("CLP Structure (Initial v1) — Dark") {
    NavigationStack {
        StructureView(previewMode: .noPublishedVersion, initialTab: .draft)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}
#endif
