//
//  CoordinatorStructureDetailViews.swift
//  Ufuq
//
//  Created by Widad Mohamed on 12/12/2026.
//

import SwiftUI
import UfuqModels

// MARK: - Secondary Rounded Button Style (Save Draft / Continue Editing)

struct CoordinatorStructureSecondaryButtonStyle: ButtonStyle {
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
                in: RoundedRectangle(cornerRadius: 14)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 1. Stage Guidance Editor / Inspector Sheet

struct StructureStageEditorPayload: Identifiable {
    let id: String
    let index: Int
    let totalCount: Int
    let stageDefinition: JourneyStageDefinition
    let publishedBaseline: JourneyStageDefinition?
    let dueAt: Date?
    let isEditable: Bool
}

struct StructureStageEditorSheet: View {
    let payload: StructureStageEditorPayload
    let onApply: (JourneyStageDefinition) -> Void
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var instructions: String
    @State private var evidenceItems: [String]
    @State private var newEvidenceText = ""
    @State private var daysAfterStart: Int
    @State private var validationMessage: String?

    init(
        payload: StructureStageEditorPayload,
        onApply: @escaping (JourneyStageDefinition) -> Void = { _ in },
        onMoveUp: (() -> Void)? = nil,
        onMoveDown: (() -> Void)? = nil
    ) {
        self.payload = payload
        self.onApply = onApply
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self._instructions = State(initialValue: payload.stageDefinition.instructions)
        self._evidenceItems = State(initialValue: payload.stageDefinition.requiredEvidence)
        self._daysAfterStart = State(initialValue: max(0, payload.stageDefinition.daysAfterStart))
    }

    private var workingDefinition: JourneyStageDefinition {
        JourneyStageDefinition(
            stage: payload.stageDefinition.stage,
            instructions: instructions,
            requiredEvidence: evidenceItems,
            daysAfterStart: daysAfterStart,
            reviewerRole: payload.stageDefinition.reviewerRole
        ).normalizedCopy()
    }

    private var differsFromPublished: Bool {
        guard let baseline = payload.publishedBaseline else { return false }
        return !workingDefinition.hasSameContent(as: baseline)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    stageSummaryCard

                    if payload.isEditable {
                        editableGuidanceCard
                        editableEvidenceCard
                        editableScheduleCard

                        if onMoveUp != nil || onMoveDown != nil || differsFromPublished {
                            stageActionsCard
                        }
                    } else {
                        readOnlyGuidanceCard
                    }

                    if let validationMessage {
                        UfuqCard {
                            Label("Guidance required", systemImage: "exclamationmark.triangle")
                                .font(.subheadline.weight(.semibold))
                            Text(validationMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .scrollDismissesKeyboard(.interactively)
            .background {
                UfuqSupervisionBackground()
                    .ignoresSafeArea()
            }
            .navigationTitle(payload.isEditable ? "Edit stage" : "Stage details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(payload.isEditable ? "Cancel" : "Done") {
                        dismiss()
                    }
                }
                if payload.isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Apply") {
                            applyChanges()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private var stageSummaryCard: some View {
        UfuqCard {
            Text("Stage \(payload.index + 1) of \(payload.totalCount) · \(payload.stageDefinition.stage.structureStageName)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)

            Text(payload.stageDefinition.stage.structureTitle)
                .font(.title3.bold())

            Text(scheduleSummaryLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !payload.isEditable {
                Text("Published stages are read-only. Switch to the Draft version to edit guidance or stage order.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private var scheduleSummaryLine: String {
        let schedule = workingDefinition.structureScheduleLabel
        if let dueAt = payload.dueAt {
            return "\(payload.stageDefinition.stage.structureStageName) · \(schedule) · Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))"
        }
        return "\(payload.stageDefinition.stage.structureStageName) · \(schedule)"
    }

    private var editableGuidanceCard: some View {
        UfuqCard {
            Text("Milestone guidance")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            TextField(
                "Describe required reflection or deliverable guidance",
                text: $instructions,
                axis: .vertical
            )
            .lineLimit(3...8)
            .padding(UfuqTheme.contentSpacing)
            .background(
                UfuqTheme.background.opacity(0.65),
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .onChange(of: instructions) { _, _ in
                validationMessage = nil
            }
        }
    }

    private var editableEvidenceCard: some View {
        UfuqCard {
            Text("Required evidence")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if evidenceItems.isEmpty {
                Text("No specific evidence items listed yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(evidenceItems.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Divider()
                    }
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        Text(item)
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Button(role: .destructive) {
                            evidenceItems.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(UfuqTheme.destructive)
                                .frame(minWidth: 36, minHeight: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(item)")
                    }
                }
            }

            HStack(spacing: UfuqTheme.compactSpacing) {
                TextField("Add evidence requirement", text: $newEvidenceText)
                    .font(.subheadline)
                    .submitLabel(.done)
                    .onSubmit {
                        appendEvidenceItem()
                    }
                    .padding(.horizontal, UfuqTheme.contentSpacing)
                    .frame(minHeight: 44)
                    .background(
                        UfuqTheme.background.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                            .strokeBorder(UfuqTheme.border, lineWidth: 1)
                            .allowsHitTesting(false)
                    }

                Button("Add") {
                    appendEvidenceItem()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .frame(minWidth: 48, minHeight: 44)
                .disabled(newEvidenceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
    }

    private var editableScheduleCard: some View {
        UfuqCard {
            Text("Schedule timing")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Stepper(value: $daysAfterStart, in: 0...180, step: 7) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(workingDefinition.structureScheduleLabel)
                        .font(.subheadline.weight(.semibold))
                    Text("\(daysAfterStart) days after journey start")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if daysAfterStart != payload.stageDefinition.stage.defaultDaysAfterStart {
                Button("Reset to standard schedule (\(payload.stageDefinition.stage.canonicalScheduleLabel))") {
                    daysAfterStart = payload.stageDefinition.stage.defaultDaysAfterStart
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
                .frame(minHeight: 36, alignment: .leading)
            }
        }
    }

    private var stageActionsCard: some View {
        UfuqCard {
            Text("Stage order & reset")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if let onMoveUp {
                Button {
                    onMoveUp()
                    dismiss()
                } label: {
                    Label("Move stage earlier", systemImage: "arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(UfuqTheme.action)
            }

            if let onMoveDown {
                if onMoveUp != nil {
                    Divider()
                }
                Button {
                    onMoveDown()
                    dismiss()
                } label: {
                    Label("Move stage later", systemImage: "arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(UfuqTheme.action)
            }

            if let baseline = payload.publishedBaseline, differsFromPublished {
                if onMoveUp != nil || onMoveDown != nil {
                    Divider()
                }
                Button {
                    instructions = baseline.instructions
                    evidenceItems = baseline.requiredEvidence
                    daysAfterStart = baseline.daysAfterStart
                } label: {
                    Label("Restore published stage guidance", systemImage: "arrow.counterclockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var readOnlyGuidanceCard: some View {
        UfuqCard {
            Text("Milestone guidance")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Text(payload.stageDefinition.instructions)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !payload.stageDefinition.requiredEvidence.isEmpty {
                Divider()

                Text("Required evidence")
                    .font(.subheadline.weight(.semibold))

                ForEach(Array(payload.stageDefinition.requiredEvidence.enumerated()), id: \.offset) { _, requirement in
                    Label(requirement, systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func appendEvidenceItem() {
        let trimmed = newEvidenceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        evidenceItems.append(trimmed)
        newEvidenceText = ""
    }

    private func applyChanges() {
        appendEvidenceItem()
        let cleaned = workingDefinition
        guard !cleaned.instructions.isEmpty else {
            validationMessage = "Enter guidance instructions for \(cleaned.stage.structureTitle) before applying changes."
            return
        }
        onApply(cleaned)
        dismiss()
    }
}

// MARK: - 2. CLP Structure Publish Review Screen

struct StructurePublishReviewView: View {
    let cohortID: String?
    let publishedTemplate: JourneyTemplate?
    let draftStages: [JourneyStageDefinition]
    let diff: CoordinatorStructureDiff
    let onPublished: (JourneyTemplate) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var hasReviewedScope = false
    @State private var isPublishing = false
    @State private var publishErrorMessage: String?

    init(
        cohortID: String?,
        publishedTemplate: JourneyTemplate?,
        draftStages: [JourneyStageDefinition],
        diff: CoordinatorStructureDiff,
        initialAcknowledged: Bool = false,
        onPublished: @escaping (JourneyTemplate) -> Void = { _ in }
    ) {
        self.cohortID = cohortID
        self.publishedTemplate = publishedTemplate
        self.draftStages = draftStages
        self.diff = diff
        self._hasReviewedScope = State(initialValue: initialAcknowledged)
        self.onPublished = onPublished
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text(diff.versionTransitionLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                updateSummaryCard

                acknowledgementButton

                if let publishErrorMessage {
                    UfuqCard {
                        Label("Publication unavailable", systemImage: "lock.shield")
                            .font(.headline)

                        Text(publishErrorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(spacing: UfuqTheme.contentSpacing) {
                    Button {
                        Task { await submitPublication() }
                    } label: {
                        if isPublishing {
                            HStack(spacing: UfuqTheme.compactSpacing) {
                                ProgressView()
                                Text("Publishing…")
                            }
                        } else {
                            Text("Publish version \(diff.draftVersion)")
                        }
                    }
                    .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                    .disabled(!hasReviewedScope || !diff.hasChanges || isPublishing)

                    Button {
                        dismiss()
                    } label: {
                        Text("Continue editing")
                    }
                    .buttonStyle(CoordinatorStructureSecondaryButtonStyle())
                    .disabled(isPublishing)
                }
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing)
            .foregroundStyle(UfuqTheme.ink)
        }
        .background {
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Review structure")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var updateSummaryCard: some View {
        UfuqCard {
            Text("CLP structure update")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 4) {
                Text("What changes")
                    .font(.subheadline.bold())

                Text(diff.reviewWhatChangesSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text("Apply to")
                    .font(.subheadline.bold())

                Text(diff.applyToHeadline)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(diff.applyToDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text("Impact")
                    .font(.subheadline.bold())

                Text(diff.impactDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)
        }
    }

    private var acknowledgementButton: some View {
        Button {
            guard !isPublishing else { return }
            hasReviewedScope.toggle()
            publishErrorMessage = nil
        } label: {
            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                Image(systemName: hasReviewedScope ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(hasReviewedScope ? UfuqTheme.action : .secondary)
                    .accessibilityHidden(true)

                Text("I reviewed the affected cohort and publication scope.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isPublishing)
        .accessibilityLabel("I reviewed the affected cohort and publication scope.")
        .accessibilityValue(hasReviewedScope ? "Checked" : "Unchecked")
        .accessibilityAddTraits(.isButton)
    }

    @MainActor
    private func submitPublication() async {
        guard !isPublishing else { return }
        isPublishing = true
        publishErrorMessage = nil
        defer { isPublishing = false }

        do {
            let published = try await CoordinatorStructureService().publishDraft(
                cohortID: cohortID,
                publishedTemplate: publishedTemplate,
                draftVersion: diff.draftVersion,
                stages: draftStages,
                acknowledgedScope: hasReviewedScope
            )
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
            dismiss()
            onPublished(published)
        } catch {
            publishErrorMessage = error.localizedDescription
        }
    }
}

// MARK: - 3. Draft Saved Confirmation Overlay

struct DraftSavedConfirmationOverlay: View {
    let onContinueEditing: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.black
                .opacity(colorScheme == .dark ? 0.66 : 0.48)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text("Draft saved")
                    .font(.title3.bold())
                    .foregroundStyle(UfuqTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("Your work is saved and has not been submitted or published.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onContinueEditing) {
                    Text("Continue Editing")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                .padding(.top, UfuqTheme.compactSpacing)
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 360, alignment: .leading)
            .background(
                UfuqTheme.surface,
                in: RoundedRectangle(cornerRadius: UfuqTheme.radius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

// MARK: - 4. CLP Structure Published Confirmation Overlay

struct StructurePublishedConfirmationOverlay: View {
    let onDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.black
                .opacity(colorScheme == .dark ? 0.66 : 0.48)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text("CLP structure published")
                    .font(.title3.bold())
                    .foregroundStyle(UfuqTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("The updated milestone structure is available to the cohort.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onDone) {
                    Text("Done")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                .padding(.top, UfuqTheme.compactSpacing)
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 360, alignment: .leading)
            .background(
                UfuqTheme.surface,
                in: RoundedRectangle(cornerRadius: UfuqTheme.radius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.radius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, UfuqTheme.spacing)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Publish Review — Dark") {
    let sample = CoordinatorStructureSnapshot.previewPopulated
    let diff = CoordinatorStructureDiff.compute(
        publishedTemplate: sample.publishedTemplate,
        draftStages: sample.initialDraftStages
    )
    NavigationStack {
        StructurePublishReviewView(
            cohortID: sample.primaryCohortID,
            publishedTemplate: sample.publishedTemplate,
            draftStages: sample.initialDraftStages,
            diff: diff,
            initialAcknowledged: true
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Publish Review — Light") {
    let sample = CoordinatorStructureSnapshot.previewPopulated
    let diff = CoordinatorStructureDiff.compute(
        publishedTemplate: sample.publishedTemplate,
        draftStages: sample.initialDraftStages
    )
    NavigationStack {
        StructurePublishReviewView(
            cohortID: sample.primaryCohortID,
            publishedTemplate: sample.publishedTemplate,
            draftStages: sample.initialDraftStages,
            diff: diff,
            initialAcknowledged: true
        )
    }
    .preferredColorScheme(.light)
}

#Preview("Draft Saved Confirmation — Dark") {
    ZStack {
        UfuqSupervisionBackground().ignoresSafeArea()
        DraftSavedConfirmationOverlay(onContinueEditing: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Draft Saved Confirmation — Light") {
    ZStack {
        UfuqSupervisionBackground().ignoresSafeArea()
        DraftSavedConfirmationOverlay(onContinueEditing: {})
    }
    .preferredColorScheme(.light)
}

#Preview("Structure Published Confirmation — Dark") {
    ZStack {
        UfuqSupervisionBackground().ignoresSafeArea()
        StructurePublishedConfirmationOverlay(onDone: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Structure Published Confirmation — Light") {
    ZStack {
        UfuqSupervisionBackground().ignoresSafeArea()
        StructurePublishedConfirmationOverlay(onDone: {})
    }
    .preferredColorScheme(.light)
}
#endif
