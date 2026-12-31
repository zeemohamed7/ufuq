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
    private let presentation: WorkspacePresentation
    private let requiresSelectedScope: Bool

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Environment(\.dismiss) private var dismiss
    @State private var confirmingExit = false
    @State private var confirmingReset = false
    @State private var confirmingCustomDiscard = false
    @State private var showingHistory = false
    @State private var selectedTab: VersionTab
    @State private var snapshot: CoordinatorStructureSnapshot?
    @State private var draftStages: [JourneyStageDefinition] = []
    @State private var savedStages: [JourneyStageDefinition] = []
    @State private var savedStart: Date?
    @State private var hasLocalEdits = false
    @State private var lastSavedAt: Date?

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isSavingDraft = false
    @State private var saveStatusMessage: String?

    @State private var editingStagePayload: StructureStageEditorPayload?
    @State private var isShowingPublishReview = false
    @Environment(\.showSuccess) private var showSuccess
    @State private var failedNotifications = 0
    @State private var customTitle = ""
    @State private var customInstructions = ""
    @State private var customRequirementTitle = ""
    @State private var customSubmissionType: StageSubmissionType = .pdf
    @State private var showingAddStageSheet = false
    @State private var showingScopeSheet = false
    @State private var selectedCohortID: String?
    @State private var semesterStartDate: Date?
    @State private var loadID = UUID()
    @State private var pendingScope: String?
    @State private var stagePendingDeletion: JourneyStageDefinition?

    init(
        previewMode: PreviewMode = .none,
        initialTab: VersionTab = .published,
        presentation: WorkspacePresentation = .root,
        initialCohortID: String? = nil
    ) {
        self.previewMode = previewMode
        self.presentation = presentation
        self.requiresSelectedScope = initialCohortID != nil
        self._selectedCohortID = State(initialValue: initialCohortID)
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

    private var scheduleError: CoordinatorStructureError? {
        CoordinatorStructureService.scheduleError(draftStages, start: semesterStartDate)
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
        List {
            Group {
                if isPreview { headerSection }

                if snapshot == nil && errorMessage == nil {
                    loadingCard
                } else if let errorMessage, snapshot == nil {
                    errorCard(errorMessage)
                } else if let snapshot {
                    if snapshot.primaryCohortID == nil && snapshot.grantedCohortIDs.isEmpty && snapshot.publishedTemplate == nil {
                        noCohortAccessCard
                    } else {
                        scopeSelector(snapshot).padding(.vertical, 8)
                        versionSelector.padding(.vertical, 8)
                        if selectedTab == .published {
                            Button {
                                selectedTab = .draft
                                if lastSavedAt == nil && !hasLocalEdits {
                                    Task { await saveDraft() }
                                }
                            } label: {
                                Label(lastSavedAt != nil || hasLocalEdits ? "Continue draft" : "New draft", systemImage: "square.and.pencil")
                            }
                            .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
                            .padding(.vertical, UfuqTheme.compactSpacing)
                        }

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
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: UfuqTheme.spacing, bottom: 0, trailing: UfuqTheme.spacing))
            .foregroundStyle(UfuqTheme.ink)
            .disabled(isSavingDraft || isLoading)
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(selectedTab == .draft ? .active : .inactive))
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .workspaceScreenTitle("CLP structure", presentation: presentation)
        .navigationBarBackButtonHidden(presentation == .pushed && (hasLocalEdits || isSavingDraft))
        .toolbar {
            if presentation == .pushed && (hasLocalEdits || isSavingDraft) {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.left") { confirmingExit = true }
                        .disabled(isSavingDraft)
                }
            }
        }
        .ufuqConfirmation("Unsaved draft changes", isPresented: $confirmingExit, cancelTitle: "Keep editing") {
            Button("Save and leave") {
                Task {
                    await saveDraft()
                    if !hasLocalEdits && saveStatusMessage == nil { dismiss() }
                    else { selectedTab = .draft }
                }
            }
            Button("Discard changes", role: .destructive) { dismiss() }
        } message: {
            Text("Save your changes before leaving CLP structure?")
        }
        .ufuqConfirmation("Reset draft?", isPresented: $confirmingReset, cancelTitle: "Keep editing") {
            Button("Reset draft", role: .destructive) { resetDraftToPublishedBaseline() }
        } message: {
            Text("This replaces your current edits with the latest published stages and dates.")
        }
        .navigationDestination(isPresented: $isShowingPublishReview) {
            StructurePublishReviewView(
                cohortID: snapshot?.primaryCohortID,
                publishedTemplate: publishedTemplate,
                draftStages: draftStages,
                semesterStartDate: semesterStartDate,
                diff: diff,
                onPublished: { _, failures in
                    failedNotifications = failures
                    hasLocalEdits = false
                    if failures == 0 {
                        selectedTab = .published
                        showSuccess("CLP structure published")
                    }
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
                onDelete: { deleteDraftStage(payload.stageDefinition) },
                onApply: { updated in
                    guard payload.isEditable, draftStages.indices.contains(payload.index) else { return }
                    draftStages[payload.index] = updated
                    recomputeHasLocalEdits()
                    saveStatusMessage = nil
                }
            )
        }
        .sheet(isPresented: $showingHistory) {
            if let snapshot {
                StructureHistory(versions: snapshot.publishedVersions)
                    .id(snapshot.primaryCohortID)
            }
        }
        .sheet(isPresented: $showingAddStageSheet) {
            addStageSheet
        }
        .sheet(isPresented: $showingScopeSheet) {
            scopeSheet
        }
        .ufuqConfirmation("Delete stage?", isPresented: Binding(
            get: { stagePendingDeletion != nil },
            set: { if !$0 { stagePendingDeletion = nil } }
        ), presenting: stagePendingDeletion) { stage in
            Button("Delete stage", role: .destructive) {
                deleteDraftStage(stage)
                stagePendingDeletion = nil
            }
        } message: { stage in
            Text("Remove \(stage.structureTitle) from this draft?")
        }
        .overlay {
            if failedNotifications > 0 {
                StructurePublishedConfirmationOverlay(failedNotifications: failedNotifications) {
                    failedNotifications = 0
                    selectedTab = .published
                }
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if isPreview {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
        }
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
        .ufuqGlass(radius: 16)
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
                .foregroundStyle(isSelected ? UfuqTheme.onAction : UfuqTheme.ink.opacity(0.82))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(UfuqTheme.action)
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
            if snapshot?.publishedVersions.isEmpty == false {
                Button { showingHistory = true } label: {
                    Label("Version history", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(DirectoryGlassButtonStyle())
            }
            structureSummaryCard(stages: template.stages).padding(.vertical, 8)
            if let date = template.publishedAt {
                Label("Published \(date.formatted(date: .abbreviated, time: .omitted)) · Read only", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UfuqTheme.action)
            }

            orderedStagesSection(
                stages: template.stages,
                isEditable: false
            )
        } else {
            UfuqGlassCard {
                Label("No published CLP structure", systemImage: "list.bullet.indent")
                    .font(.headline)
                Text("Start with the draft for this cohort.")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
            .padding(.top, UfuqTheme.contentSpacing)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Draft Mode Content

    @ViewBuilder
    private var draftModeContent: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text("Draft · v\(draftVersion)").font(.headline)
                Spacer()
                draftSaveStatus
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Draft · v\(draftVersion)").font(.headline)
                draftSaveStatus
            }
        }
        structureSummaryCard(stages: draftStages).padding(.vertical, 8)

        StructureDateField(title: "Semester start", date: $semesterStartDate)
            .onChange(of: semesterStartDate) { _, _ in
                saveStatusMessage = nil
                recomputeHasLocalEdits()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(UfuqTheme.action)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(UfuqTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))

        if let scheduleError {
            Label(scheduleError.localizedDescription,
                  systemImage: "exclamationmark.triangle")
                .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
        }
        orderedStagesSection(
            stages: draftStages,
            isEditable: true
        )

        if let saveStatusMessage {
            UfuqCard {
                Label("Couldn’t save draft", systemImage: "exclamationmark.triangle")
                    .font(.headline)

                Text(saveStatusMessage)
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
        }

        VStack(spacing: UfuqTheme.contentSpacing) {
            Button {
                saveStatusMessage = nil
                isShowingPublishReview = true
            } label: {
                Label("Review & publish", systemImage: "doc.text.magnifyingglass")
            }
            .buttonStyle(UfuqActionButtonStyle(emphasis: .primary))
            .disabled(scheduleError != nil || draftStages.isEmpty || isSavingDraft || (!diff.hasChanges && semesterStartDate == publishedTemplate?.semesterStartDate))

            Button {
                Task { await saveDraft() }
            } label: {
                if isSavingDraft {
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        ProgressView()
                        Text("Saving draft…")
                    }
                } else {
                    Label("Save draft", systemImage: "square.and.arrow.down")
                }
            }
            .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
            .disabled(scheduleError != nil || draftStages.isEmpty || isSavingDraft || (lastSavedAt != nil && !hasLocalEdits))
        }
        .padding(.vertical, UfuqTheme.contentSpacing)

    }

    @ViewBuilder
    private var draftSaveStatus: some View {
        if hasLocalEdits {
            Text("Unsaved changes")
                .font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)
        } else if let lastSavedAt {
            Text("Saved \(lastSavedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private func scopeSelector(_ snapshot: CoordinatorStructureSnapshot) -> some View {
        Button { showingScopeSheet = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "graduationcap.fill")
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 38, height: 38)
                    .background(UfuqTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text(snapshot.selectableScopes.first { $0.cohortID == snapshot.primaryCohortID }?.cohortName
                         ?? "Cohort \(snapshot.primaryCohortID ?? "—")")
                        .font(.headline).foregroundStyle(UfuqTheme.action)
                    Text(snapshot.programmeTitle)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").foregroundStyle(UfuqTheme.action)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.15), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose programme and cohort")
    }

    private var scopeSheet: some View {
        NavigationStack {
            List {
                if let snapshot, Set(snapshot.selectableScopes.map(\.programmeName)).count > 1 {
                    Section("Programmes") {
                        ForEach(Array(Set(snapshot.selectableScopes.map(\.programmeName))).sorted(), id: \.self) { name in
                            Text(name).font(.subheadline.weight(.semibold))
                        }
                    }
                }
                Section("Cohorts") {
                    ForEach(snapshot?.selectableScopes ?? []) { scope in
                        Button {
                            guard scope.cohortID != snapshot?.primaryCohortID else {
                                showingScopeSheet = false
                                return
                            }
                            if hasLocalEdits { pendingScope = scope.cohortID }
                            else { switchScope(scope.cohortID) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(scope.programmeName) · \(scope.cohortName)")
                                    Text(scope.academicYear.isEmpty ? (scope.isActive ? "Active" : "Inactive") : "\(scope.academicYear) · \(scope.isActive ? "Active" : "Inactive")")
                                        .font(.caption)
                                        .foregroundStyle(UfuqTheme.secondaryText)
                                }
                                Spacer()
                                if scope.cohortID == snapshot?.primaryCohortID { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
            }
            .ufuqConfirmation("Save changes before switching cohorts?", isPresented: Binding(
                get: { pendingScope != nil }, set: { if !$0 { pendingScope = nil } }
            ), presenting: pendingScope) { id in
                Button("Save draft") {
                    showingScopeSheet = false
                    Task {
                        await saveDraft()
                        if saveStatusMessage == nil { switchScope(id) }
                    }
                }
                Button("Discard", role: .destructive) { switchScope(id) }
            } message: { _ in
                Text("Discarding will remove your unsaved changes to this cohort’s draft.")
            }
            .scrollContentBackground(.hidden)
            .background { WorkspaceBackground() }
            .navigationTitle("Choose scope")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingScopeSheet = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func switchScope(_ id: String) {
        showingScopeSheet = false
        selectedCohortID = id
        snapshot = nil
        draftStages = []
        hasLocalEdits = false
        saveStatusMessage = nil
        Task { await load(resetLocalEdits: true) }
    }

    private func structureSummaryCard(stages: [JourneyStageDefinition]) -> some View {
        let dates = stages.compactMap { $0.dueDate ?? snapshot?.stageDueDates[$0.stage] }.sorted()
        return HStack(spacing: 8) {
            structureStat("\(stages.count)", "Stages", tint: UfuqTheme.action)
            structureStat(dates.first?.formatted(.dateTime.day().month(.abbreviated)) ?? "—", "First due", tint: UfuqTheme.action)
            structureStat(dates.last?.formatted(.dateTime.day().month(.abbreviated)) ?? "—", "Last due", tint: UfuqTheme.action)
        }
    }

    private func structureStat(_ value: String, _ label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold()).foregroundStyle(colorScheme == .dark ? tint : UfuqTheme.ink)
            Text(label).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .ufuqGlass(radius: 14, tint: tint.opacity(0.12))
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
                        confirmingReset = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                }
            }

            Text(diff.draftChangesCardSummary)
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .ufuqGlass(radius: 20, tint: UfuqTheme.accent.opacity(0.12))
    }

    private var publicationReviewCard: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Publication review")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Text(diff.publicationReviewCardSummary)
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .ufuqGlass(radius: 20, tint: UfuqTheme.gold.opacity(0.1))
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
        Section {
            ForEach(Array(stages.enumerated()), id: \.element.stage) { index, stageDef in
                StructureStageSwipeRow(canDelete: isEditable && stages.count > 1,
                                       onDelete: { stagePendingDeletion = stageDef }) {
                    stageRow(index: index, totalCount: stages.count, stageDef: stageDef, isEditable: isEditable)
                }
                .moveDisabled(!isEditable)
            }
            .onMove { source, destination in
                guard isEditable else { return }
                moveDraftStages(from: source, to: destination)
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text("Ordered stages")
                    .font(.title3.bold())
                    .foregroundStyle(UfuqTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isEditable {
                    Button("Add stage") {
                        customTitle = ""
                        customInstructions = ""
                        customRequirementTitle = ""
                        customSubmissionType = .pdf
                        showingAddStageSheet = true
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                }
            }
            .textCase(nil)
        }
    }

    private func deleteDraftStage(_ stage: JourneyStageDefinition) {
        guard selectedTab == .draft, draftStages.count > 1,
              let index = draftStages.firstIndex(where: { $0.stage == stage.stage }) else { return }
        withAnimation { draftStages.remove(at: index) }
        recomputeHasLocalEdits()
        saveStatusMessage = nil
    }

    private func moveDraftStages(from source: IndexSet, to destination: Int) {
        draftStages.move(fromOffsets: source, toOffset: destination)
        recomputeHasLocalEdits()
        saveStatusMessage = nil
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
                    JourneyPlanetArtwork(asset: structurePlanetAsset(stageDef.stage, index: index),
                                         phase: Double(index), showsOrbit: true)
                        .frame(width: 58, height: 58)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(stageDef.structureTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.ink)
                            .multilineTextAlignment(.leading)

                        Text(stageDef.stage.structureStageName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(stageColor(number: index + 1))
                        Text(stageSubtitle(for: stageDef))
                            .font(.caption)
                            .foregroundStyle(UfuqTheme.secondaryText)
                            .multilineTextAlignment(.leading)
                        if isEditable && dynamicTypeSize.isAccessibilitySize {
                            editStageLabel
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if isEditable && !dynamicTypeSize.isAccessibilitySize {
                        editStageLabel
                    }
                }
                .padding(.vertical, 10)
                .background {
                    GeometryReader { geometry in
                        Path { path in
                            let centerY = geometry.size.height / 2
                            if index > 0 {
                                path.move(to: CGPoint(x: 29, y: 0))
                                path.addLine(to: CGPoint(x: 29, y: centerY - 21))
                            }
                            if index < totalCount - 1 {
                                path.move(to: CGPoint(x: 29, y: centerY + 21))
                                path.addLine(to: CGPoint(x: 29, y: geometry.size.height))
                            }
                        }
                        .stroke(UfuqTheme.action.opacity(0.35), lineWidth: 1)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(index + 1). \(stageDef.structureTitle), \(stageSubtitle(for: stageDef))\(isHighlighted ? ", modified in draft" : "")")
            .accessibilityHint(isEditable ? "Opens the stage editor" : "Opens read-only stage details")
            .contextMenu {
                if isEditable {
                    Button("Move earlier", systemImage: "arrow.up") {
                        moveDraftStage(from: index, to: index - 1)
                    }
                    .disabled(index == 0)
                    Button("Move later", systemImage: "arrow.down") {
                        moveDraftStage(from: index, to: index + 1)
                    }
                    .disabled(index == totalCount - 1)
                    if let baseline = publishedBaselineByStage[stageDef.stage],
                       !stageDef.hasSameContent(as: baseline) {
                        Button("Restore published stage", systemImage: "arrow.counterclockwise") {
                            draftStages[index] = baseline
                            recomputeHasLocalEdits()
                            saveStatusMessage = nil
                        }
                    }
                    if totalCount > 1 {
                        Button("Remove stage", systemImage: "minus.circle", role: .destructive) {
                            stagePendingDeletion = stageDef
                        }
                    }
                }
            }

        }
    }

    private var editStageLabel: some View {
        Label("Edit", systemImage: "pencil")
            .labelStyle(.titleAndIcon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(UfuqTheme.action)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(UfuqTheme.action.opacity(0.12), in: Capsule())
            .fixedSize()
            .frame(minHeight: 44)
    }

    private func structurePlanetAsset(_ stage: JourneyStage, index: Int) -> String {
        let palette = JourneyStage.defaults
        let planet = palette.contains(stage) ? stage : palette[index % palette.count]
        return "Journey" + planet.rawValue.prefix(1).uppercased() + planet.rawValue.dropFirst()
    }

    private func stageColor(number: Int) -> Color {
        UfuqTheme.action
    }

    private var hasCustomInput: Bool {
        !customTitle.isEmpty || !customInstructions.isEmpty || !customRequirementTitle.isEmpty || customSubmissionType != .pdf
    }

    private var addStageSheet: some View {
        NavigationStack {
            List {
                Section("Custom stage") {
                    TextField("Stage title", text: $customTitle)
                    TextField("What to do", text: $customInstructions, axis: .vertical)
                    TextField("Submission requirement", text: $customRequirementTitle)
                    Picker("Submission type", selection: $customSubmissionType) {
                        Text("Text").tag(StageSubmissionType.text)
                        Text("PDF").tag(StageSubmissionType.pdf)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Button {
                        let requirement = StageSubmissionRequirement(
                            title: customRequirementTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                            type: customSubmissionType)
                        draftStages.append(JourneyStageDefinition(
                            stage: JourneyStage(rawValue: "custom-" + UUID().uuidString),
                            instructions: customInstructions, requiredEvidence: [requirement.title],
                            daysAfterStart: 0, reviewerRole: .supervisor, title: customTitle,
                            submissionRequirements: [requirement]
                        ).normalizedCopy())
                        recomputeHasLocalEdits()
                        showingAddStageSheet = false
                    } label: {
                        Label("Add custom stage", systemImage: "plus")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .disabled(customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              customInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              customRequirementTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(JourneyStage.defaults.filter { stage in
                    !draftStages.contains(where: { $0.stage == stage })
                }, id: \.self) { stage in
                    Button {
                        let definition = JourneyStageDefinition(
                            stage: stage,
                            instructions: stage.baselineInstructions,
                            requiredEvidence: stage.baselineRequiredEvidence,
                            daysAfterStart: stage.defaultDaysAfterStart,
                            reviewerRole: .supervisor,
                            submissionRequirements: stage.baselineRequiredEvidence.map {
                                StageSubmissionRequirement(title: $0, type: customSubmissionType)
                            }
                        )
                        draftStages.append(definition)
                        recomputeHasLocalEdits()
                        showingAddStageSheet = false
                    } label: {
                        Label(stage.structureTitle, systemImage: "plus.circle")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { WorkspaceBackground() }
            .navigationTitle("Add stage")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cancel") {
                        if hasCustomInput { confirmingCustomDiscard = true }
                        else { showingAddStageSheet = false }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(hasCustomInput)
        .ufuqConfirmation("Discard new stage?", isPresented: $confirmingCustomDiscard, cancelTitle: "Keep editing") {
            Button("Discard stage", role: .destructive) { showingAddStageSheet = false }
        } message: {
            Text("This stage hasn’t been added to your draft yet.")
        }
    }

    private func stageSubtitle(for stageDef: JourneyStageDefinition) -> String {
        if let dueDate = stageDef.dueDate {
            return "Due \(dueDate.formatted(.dateTime.day().month(.abbreviated).year()))"
        }
        if let dueAt = snapshot?.stageDueDates[stageDef.stage] {
            return "Due \(dueAt.formatted(.dateTime.day().month(.abbreviated).year()))"
        }
        return "Date not set"
    }

    // MARK: - Supporting State Cards

    private var loadingCard: some View {
        VStack(spacing: UfuqTheme.spacing) {
            skeletonBlock(height: 78)
            skeletonBlock(height: 52)
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in skeletonBlock(height: 66) }
            }
            ForEach(0..<5, id: \.self) { _ in
                HStack(spacing: 16) {
                    Circle().fill(UfuqTheme.ink.opacity(0.09)).frame(width: 58, height: 58)
                    VStack(alignment: .leading, spacing: 10) {
                        skeletonBlock(height: 18)
                        skeletonBlock(height: 12).frame(maxWidth: 130)
                        skeletonBlock(height: 12).frame(maxWidth: 180)
                    }
                    Spacer(minLength: 16)
                }
                .frame(minHeight: 94)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading CLP structure")
        .allowsHitTesting(false)
    }

    private func skeletonBlock(height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: min(16, height / 3))
            .fill(UfuqTheme.ink.opacity(0.09))
            .frame(height: height)
            .frame(maxWidth: .infinity)
    }

    private func errorCard(_ message: String) -> some View {
        UfuqCard {
            Label("Unable to load CLP structure", systemImage: "exclamationmark.triangle")
                .font(.headline)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)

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
            Label("Some details couldn't be verified", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))

            HStack {
                Text("\(warnings.count) check\(warnings.count == 1 ? "" : "s")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.gold)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(UfuqTheme.secondaryText)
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
            isEditable: isEditable,
            semesterStartDate: semesterStartDate,
            previousDue: draftStages.prefix(index).reversed().compactMap(\.dueDate).first,
            nextDue: draftStages.dropFirst(index + 1).compactMap(\.dueDate).first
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
        semesterStartDate = publishedTemplate?.semesterStartDate
        recomputeHasLocalEdits()
        saveStatusMessage = nil
    }

    private func recomputeHasLocalEdits() {
        hasLocalEdits = semesterStartDate != savedStart || savedStages.count != draftStages.count
            || !zip(savedStages, draftStages).allSatisfy { $0.hasSameContent(as: $1) }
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
                stages: draftStages,
                semesterStartDate: semesterStartDate
            )
            hasLocalEdits = false
            savedStart = semesterStartDate
            savedStages = draftStages
            lastSavedAt = savedDate
            showSuccess("CLP draft saved")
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
        let token = UUID()
        loadID = token
        defer { if token == loadID { isLoading = false } }

        do {
            let preferred = selectedCohortID ?? UserDefaults.standard.string(forKey: "ufuq.structure.selectedCohort.\(uid)")
            let loaded = try await CoordinatorStructureService().fetchSnapshot(uid: uid, cohortID: preferred)
            guard token == loadID, authentication.account?.id == uid, !Task.isCancelled else { return }
            if requiresSelectedScope, let selectedCohortID, loaded.primaryCohortID != selectedCohortID {
                throw FirebaseAcademicAccessService.ServiceError.notAuthorized
            }
            let changedScope = snapshot?.primaryCohortID != loaded.primaryCohortID
            snapshot = loaded
            selectedCohortID = loaded.primaryCohortID
            UserDefaults.standard.set(loaded.primaryCohortID, forKey: "ufuq.structure.selectedCohort.\(uid)")
            if resetLocalEdits || changedScope || !hasLocalEdits {
                savedStart = loaded.draftStartDate
                savedStages = loaded.initialDraftStages
                semesterStartDate = loaded.draftStartDate
                draftStages = loaded.initialDraftStages
                hasLocalEdits = false
                lastSavedAt = loaded.lastSavedAt
            }
        } catch {
            guard token == loadID else { return }
            errorMessage = error.localizedDescription
        }
    }
}

/// ScrollView rows need their own horizontal reveal; native swipeActions only attach to List rows.
private struct StructureStageSwipeRow<Content: View>: View {
    let canDelete: Bool
    let onDelete: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var offset: CGFloat = 0
    @State private var gestureStart: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .trailing) {
            if canDelete && offset < 0 {
                Button(role: .destructive) {
                    close()
                    onDelete()
                } label: {
                    Label("Delete", systemImage: "trash")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(UfuqTheme.onAction)
                        .frame(width: 72)
                        .frame(height: 56)
                        .background(UfuqTheme.destructive, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete stage")
            }
            content()
                .offset(x: offset)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 20)
                        .onChanged { value in
                            guard canDelete, abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                            offset = min(0, max(-80, gestureStart + value.translation.width))
                        }
                        .onEnded { value in
                            guard canDelete else { return }
                            let reveal = abs(value.translation.width) > abs(value.translation.height) * 1.5 && offset < -36
                            withAnimation(reduceMotion ? nil : .snappy) {
                                offset = reveal ? -80 : 0
                                gestureStart = offset
                            }
                        }
                )
        }
        .clipped()
        .accessibilityActions {
            if canDelete {
                Button("Delete stage", action: onDelete)
            }
        }
        .onChange(of: canDelete) { _, _ in close() }
    }

    private func close() {
        withAnimation(reduceMotion ? nil : .snappy) {
            offset = 0
            gestureStart = 0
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

private struct StructureHistory: View {
    let versions: [JourneyTemplate]
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String?
    @State private var comparisonID: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let current = versions.first(where: { $0.id == selectedID }) ?? versions.first {
                    let earlier = versions.filter { $0.version < current.version }
                    let previous = earlier.first { $0.id == comparisonID }
                    LazyVStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                        UfuqGlassCard {
                            Picker("Published version", selection: Binding(
                                get: { current.id },
                                set: { selectedID = $0; comparisonID = nil }
                            )) {
                                ForEach(versions) { version in
                                    Text("Version \(version.version)").tag(version.id)
                                }
                            }.pickerStyle(.menu).labelsHidden().font(.title2.bold())
                            if let date = current.publishedAt {
                                Label("Published \(date.formatted(date: .abbreviated, time: .omitted)) · Read only",
                                      systemImage: "lock").font(.subheadline)
                            }
                            if let summary = current.changeSummary, !summary.isEmpty {
                                Text(summary).font(.subheadline)
                            }
                            if !earlier.isEmpty {
                                Divider()
                                HStack {
                                    Text("Compare with")
                                    Spacer()
                                    Picker("Compare with", selection: $comparisonID) {
                                        Text("None").tag(nil as String?)
                                        ForEach(earlier) { version in
                                            Text("Version \(version.version)").tag(Optional(version.id))
                                        }
                                    }.labelsHidden()
                                }
                            }
                            if let previous { startDate(previous) }
                            startDate(current)
                        }
                        ForEach(Array(current.stages.enumerated()), id: \.offset) { index, stage in
                            let oldIndex = previous?.stages.firstIndex { $0.stage == stage.stage }
                            UfuqGlassCard {
                                if let previous {
                                    if let oldIndex {
                                        let old = previous.stages[oldIndex]
                                        if old != stage || oldIndex != index {
                                            badge("Changed")
                                            details(old, index: oldIndex, version: previous.version)
                                            Divider()
                                        } else {
                                            badge("Unchanged")
                                        }
                                    } else {
                                        badge("Added")
                                    }
                                }
                                details(stage, index: index, version: current.version)
                            }
                        }
                        if let previous {
                            ForEach(Array(previous.stages.enumerated()), id: \.offset) { index, stage in
                                if !current.stages.contains(where: { $0.stage == stage.stage }) {
                                    UfuqGlassCard {
                                        badge("Removed")
                                        details(stage, index: index, version: previous.version)
                                    }
                                }
                            }
                        }
                    }.padding(UfuqTheme.spacing)
                }
            }
            .background { WorkspaceBackground() }
            .navigationTitle("Version history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(UfuqTheme.action)
    }

    private func badge(_ title: String) -> some View {
        Text(title).font(.caption.bold()).foregroundStyle(UfuqTheme.action)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(UfuqTheme.action.opacity(0.1), in: Capsule())
    }

    @ViewBuilder private func startDate(_ version: JourneyTemplate) -> some View {
        if let date = version.semesterStartDate {
            Text("v\(version.version) · Semester starts \(date.formatted(date: .abbreviated, time: .omitted))")
                .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    @ViewBuilder private func details(_ stage: JourneyStageDefinition, index: Int, version: Int) -> some View {
        Text("v\(version) · Stage \(index + 1)").font(.caption.bold()).foregroundStyle(UfuqTheme.action)
        Text(stage.structureTitle).font(.headline)
        Text(stage.instructions).font(.subheadline)
        Text("Required evidence").font(.subheadline.bold())
        if let fields = stage.submissionRequirements {
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                Text("• \(field.title) · \(field.type == .pdf ? "PDF" : "Text")\(field.optional ? " · Optional" : "")")
                    .font(.subheadline)
            }
        } else {
            ForEach(Array(stage.requiredEvidence.enumerated()), id: \.offset) { _, item in
                Text("• \(item)").font(.subheadline)
            }
        }
        let due = stage.dueDate?.formatted(date: .abbreviated, time: .omitted) ?? "\(stage.daysAfterStart) days after start"
        Text("Due \(due) · Reviewed by \(stage.reviewerRole.rawValue)")
            .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
    }
}
