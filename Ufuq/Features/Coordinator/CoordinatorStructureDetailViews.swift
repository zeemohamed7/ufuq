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

struct StructureDateField: View {
    let title: String
    @Binding var date: Date?
    @State private var choosing = false
    @State private var selection = Date()

    var body: some View {
        Button {
            selection = date ?? Date()
            choosing = true
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(date?.formatted(date: .abbreviated, time: .omitted) ?? "Choose date")
                Image(systemName: "calendar")
            }
            .frame(minHeight: 44)
        }
        .sheet(isPresented: $choosing) {
            NavigationStack {
                DatePicker(title, selection: $selection, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { WorkspaceBackground() }
                    .navigationTitle(title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { choosing = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                date = Calendar.current.startOfDay(for: selection)
                                choosing = false
                            }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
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

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var stageTitle: String
    @State private var instructions: String
    @State private var evidenceItems: [StageSubmissionRequirement]
    @State private var newEvidenceText = ""
    @State private var newEvidenceType: StageSubmissionType = .pdf
    @State private var daysAfterStart: Int
    @State private var dueDate: Date?
    @State private var validationMessage: String?

    init(
        payload: StructureStageEditorPayload,
        onApply: @escaping (JourneyStageDefinition) -> Void = { _ in }
    ) {
        self.payload = payload
        self.onApply = onApply
        self._stageTitle = State(initialValue: payload.stageDefinition.structureTitle)
        self._instructions = State(initialValue: payload.stageDefinition.instructions)
        self._evidenceItems = State(initialValue: payload.stageDefinition.resolvedSubmissionRequirements)
        self._daysAfterStart = State(initialValue: max(0, payload.stageDefinition.daysAfterStart))
        self._dueDate = State(initialValue: payload.stageDefinition.dueDate)
    }

    private var workingDefinition: JourneyStageDefinition {
        JourneyStageDefinition(
            stage: payload.stageDefinition.stage,
            instructions: instructions,
            requiredEvidence: evidenceItems.map(\.title),
            daysAfterStart: daysAfterStart,
            reviewerRole: payload.stageDefinition.reviewerRole,
            dueDate: dueDate,
            title: stageTitle == payload.stageDefinition.stage.structureTitle ? nil : stageTitle,
            submissionRequirements: evidenceItems.map { StageSubmissionRequirement(title: $0.title, type: $0.type, isRequired: $0.isRequired ?? true) }
        ).normalizedCopy()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    stageSummaryCard

                    if payload.isEditable {
                        editableStageContainer

                    } else {
                        readOnlyGuidanceCard
                    }

                    if let validationMessage {
                        UfuqGlassCard {
                            Label("Guidance required", systemImage: "exclamationmark.triangle")
                                .font(.subheadline.weight(.semibold))
                            Text(validationMessage)
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }
                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .scrollDismissesKeyboard(.interactively)
            .background {
                WorkspaceBackground()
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

    private var editableStageContainer: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            editableGuidanceCard
            editableEvidenceCard
            editableScheduleCard
        }
    }

    private var planetAsset: String {
        let palette = JourneyStage.defaults
        let stage = payload.stageDefinition.stage
        let planet = palette.contains(stage) ? stage : palette[payload.index % palette.count]
        return "Journey" + planet.rawValue.prefix(1).uppercased() + planet.rawValue.dropFirst()
    }

    private var stageSummaryCard: some View {
        UfuqGlassCard {
            HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Stage \(payload.index + 1) of \(payload.totalCount) · \(payload.stageDefinition.stage.structureStageName)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                    if payload.isEditable {
                        TextField("Stage title", text: $stageTitle, axis: .vertical)
                            .font(.title3.bold())
                            .accessibilityLabel("Stage title")
                    } else {
                        Text(payload.stageDefinition.structureTitle).font(.title3.bold())
                    }
                    Text(scheduleSummaryLine)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                JourneyPlanetArtwork(asset: planetAsset, phase: Double(payload.index), showsOrbit: true)
                    .frame(width: 68, height: 68)
            }
        }
    }

    private var scheduleSummaryLine: String {
        let date = (dueDate ?? payload.dueAt)?.formatted(date: .abbreviated, time: .omitted)
        return date.map { "Due \($0)" } ?? "Date not set"
    }

    private var editableGuidanceCard: some View {
        UfuqGlassCard {
            Text("What to do")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            TextField(
                "What students should do",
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
        UfuqGlassCard {
            Text("What to submit")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if evidenceItems.isEmpty {
                Text("No specific evidence items listed yet.")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            } else {
                ForEach(Array(evidenceItems.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Divider()
                    }
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Requirement", text: $evidenceItems[index].title)
                                .font(.subheadline)
                            Picker("Submission type for \(item.title)", selection: $evidenceItems[index].type) {
                                Text("Text").tag(StageSubmissionType.text)
                                Text("PDF").tag(StageSubmissionType.pdf)
                            }
                            .pickerStyle(.segmented)
                            Toggle("Optional field", isOn: $evidenceItems[index].optional)
                                .font(.subheadline)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Button(role: .destructive) {
                            evidenceItems.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(UfuqTheme.destructive)
                                .frame(minWidth: 36, minHeight: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(item.title)")
                    }
                }
            }

            Picker("New requirement submission type", selection: $newEvidenceType) {
                Text("Text").tag(StageSubmissionType.text)
                Text("PDF").tag(StageSubmissionType.pdf)
            }
            .pickerStyle(.segmented)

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
                .disabled(newEvidenceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || evidenceItems.count >= 8)
            }
            .padding(.top, 4)
            Text("Up to 8 fields. PDF requirements are supplied together in one PDF.")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private var editableScheduleCard: some View {
        UfuqGlassCard {
            Text("When it’s due")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            StructureDateField(title: "Due date", date: $dueDate)
                .font(.subheadline.weight(.semibold))

        }
    }

    private var readOnlyGuidanceCard: some View {
        UfuqGlassCard {
            Text("Milestone guidance")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Text(payload.stageDefinition.instructions)
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)

            if !payload.stageDefinition.requiredEvidence.isEmpty {
                Divider()

                Text("Submission fields")
                    .font(.subheadline.weight(.semibold))

                ForEach(Array(payload.stageDefinition.resolvedSubmissionRequirements.enumerated()), id: \.offset) { _, requirement in
                    Label("\(requirement.title) · \(requirement.type == .pdf ? "PDF" : "Text") · \(requirement.optional ? "Optional" : "Required")", systemImage: requirement.type == .pdf ? "doc" : "text.alignleft")
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
    }

    private func appendEvidenceItem() {
        let trimmed = newEvidenceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, evidenceItems.count < 8 else { return }
        evidenceItems.append(StageSubmissionRequirement(title: trimmed, type: newEvidenceType))
        newEvidenceText = ""
    }

    private func applyChanges() {
        appendEvidenceItem()
        let cleaned = workingDefinition
        guard cleaned.resolvedSubmissionRequirements.count <= 8 else {
            validationMessage = "Use at most 8 submission fields."
            return
        }
        guard !stageTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            validationMessage = "Enter a stage title."
            return
        }
        guard !cleaned.instructions.isEmpty else {
            validationMessage = "Enter guidance instructions for \(cleaned.structureTitle) before applying changes."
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
    let semesterStartDate: Date?
    let diff: CoordinatorStructureDiff
    let onPublished: (JourneyTemplate, Int) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var hasReviewedScope = false
    @State private var isPublishing = false
    @State private var publishErrorMessage: String?

    private var hasPublishableChanges: Bool {
        diff.hasChanges || semesterStartDate != publishedTemplate?.semesterStartDate
    }

    init(
        cohortID: String?,
        publishedTemplate: JourneyTemplate?,
        draftStages: [JourneyStageDefinition],
        semesterStartDate: Date?,
        diff: CoordinatorStructureDiff,
        initialAcknowledged: Bool = false,
        onPublished: @escaping (JourneyTemplate, Int) -> Void = { _, _ in }
    ) {
        self.cohortID = cohortID
        self.publishedTemplate = publishedTemplate
        self.draftStages = draftStages
        self.semesterStartDate = semesterStartDate
        self.diff = diff
        self._hasReviewedScope = State(initialValue: initialAcknowledged)
        self.onPublished = onPublished
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text(diff.versionTransitionLabel)
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)

                updateSummaryCard

                acknowledgementButton

                if let publishErrorMessage {
                    UfuqCard {
                        Label("Publication unavailable", systemImage: "lock.shield")
                            .font(.headline)

                        Text(publishErrorMessage)
                            .font(.subheadline)
                            .foregroundStyle(UfuqTheme.secondaryText)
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
                    .disabled(!hasReviewedScope || !hasPublishableChanges || isPublishing)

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
            WorkspaceBackground()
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

                Text(!diff.hasChanges && hasPublishableChanges ? "Semester start changed." : diff.reviewWhatChangesSummary)
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text("Apply to")
                    .font(.subheadline.bold())

                Text(diff.applyToHeadline)
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)

                Text(diff.applyToDescription)
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text("Impact")
                    .font(.subheadline.bold())

                Text(diff.impactDescription)
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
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
                    .foregroundStyle(UfuqTheme.secondaryText)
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
                semesterStartDate: semesterStartDate,
                acknowledgedScope: hasReviewedScope
            )
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
            dismiss()
            onPublished(published.template, published.failedNotifications)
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
                    .foregroundStyle(UfuqTheme.secondaryText)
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
    var failedNotifications = 0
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

                if failedNotifications > 0 {
                    UfuqFeedback(kind: .warning, message:
                        "The changes are live. Couldn’t confirm delivery of \(failedNotifications) \(failedNotifications == 1 ? "notification" : "notifications"). Let the cohort know separately.")
                } else {
                    UfuqFeedback(kind: .success, message: "The updated milestone structure is live.")
                }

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
            semesterStartDate: Date(),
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
            semesterStartDate: Date(),
            diff: diff,
            initialAcknowledged: true
        )
    }
    .preferredColorScheme(.light)
}

#Preview("Draft Saved Confirmation — Dark") {
    ZStack {
        WorkspaceBackground().ignoresSafeArea()
        DraftSavedConfirmationOverlay(onContinueEditing: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Draft Saved Confirmation — Light") {
    ZStack {
        WorkspaceBackground().ignoresSafeArea()
        DraftSavedConfirmationOverlay(onContinueEditing: {})
    }
    .preferredColorScheme(.light)
}

#Preview("Structure Published Confirmation — Dark") {
    ZStack {
        WorkspaceBackground().ignoresSafeArea()
        StructurePublishedConfirmationOverlay(onDone: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Structure Published Confirmation — Light") {
    ZStack {
        WorkspaceBackground().ignoresSafeArea()
        StructurePublishedConfirmationOverlay(onDone: {})
    }
    .preferredColorScheme(.light)
}
#endif
