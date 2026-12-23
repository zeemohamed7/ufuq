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
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var stageTitle: String
    @State private var instructions: String
    @State private var evidenceItems: [String]
    @State private var newEvidenceText = ""
    @State private var daysAfterStart: Int
    @State private var dueDate: Date?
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
        self._stageTitle = State(initialValue: payload.stageDefinition.structureTitle)
        self._instructions = State(initialValue: payload.stageDefinition.instructions)
        self._evidenceItems = State(initialValue: payload.stageDefinition.requiredEvidence)
        self._daysAfterStart = State(initialValue: max(0, payload.stageDefinition.daysAfterStart))
        self._dueDate = State(initialValue: payload.stageDefinition.dueDate)
    }

    private var workingDefinition: JourneyStageDefinition {
        JourneyStageDefinition(
            stage: payload.stageDefinition.stage,
            instructions: instructions,
            requiredEvidence: evidenceItems,
            daysAfterStart: daysAfterStart,
            reviewerRole: payload.stageDefinition.reviewerRole,
            dueDate: dueDate,
            title: stageTitle == payload.stageDefinition.stage.structureTitle ? nil : stageTitle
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
                        editableStageContainer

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
                .strokeBorder(UfuqTheme.accent.opacity(0.42), lineWidth: 1)
        }
    }

    private var stageSummaryCard: some View {
        UfuqCard {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(0..<payload.totalCount, id: \.self) { index in
                            let selected = index == payload.index
                            Text("\(index + 1)")
                                .font(.caption2.bold())
                                .foregroundStyle(selected ? UfuqTheme.ink : stageRailColor(index))
                                .frame(width: selected ? 38 : 32, height: selected ? 38 : 32)
                                .background(stageRailColor(index).opacity(selected ? 0.9 : 0.16), in: Circle())
                                .overlay { Circle().stroke(stageRailColor(index).opacity(0.7)) }
                                .id(index)
                            if index < payload.totalCount - 1 {
                                Rectangle().fill(UfuqTheme.border).frame(width: 5, height: 1)
                            }
                        }
                    }
                }
                .onAppear { reader.scrollTo(payload.index, anchor: .center) }
            }

            Text("\(payload.stageDefinition.stage.structureStageName) · Stage \(payload.index + 1) of \(payload.totalCount)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(stageRailColor(payload.index))

            if payload.isEditable {
                TextField("Stage title", text: $stageTitle, axis: .vertical)
                    .font(.title3.bold())
                    .accessibilityLabel("Stage title")
            } else {
                Text(payload.stageDefinition.structureTitle).font(.title3.bold())
            }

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

    private func stageRailColor(_ index: Int) -> Color {
        switch index % 7 {
        case 0: return UfuqTheme.action
        case 1: return Color(red: 0.48, green: 0.62, blue: 1)
        case 2: return Color(red: 0.35, green: 0.67, blue: 1)
        case 3: return Color(red: 0.28, green: 0.82, blue: 0.86)
        case 4: return Color(red: 0.35, green: 0.86, blue: 0.55)
        case 5: return UfuqTheme.gold
        default: return Color(red: 0.95, green: 0.42, blue: 0.58)
        }
    }

    private var scheduleSummaryLine: String {
        let date = (dueDate ?? payload.dueAt)?.formatted(date: .abbreviated, time: .omitted)
        return date.map { "Due \($0)" } ?? "Date not set"
    }

    private var editableGuidanceCard: some View {
        UfuqCard {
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
        UfuqCard {
            Text("What to submit")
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
            Text("When it’s due")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            StructureDateField(title: "Due date", date: $dueDate)
                .font(.subheadline.weight(.semibold))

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
                    stageTitle = baseline.structureTitle
                    instructions = baseline.instructions
                    evidenceItems = baseline.requiredEvidence
                    daysAfterStart = baseline.daysAfterStart
                    dueDate = baseline.dueDate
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
    let onPublished: (JourneyTemplate) -> Void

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
        onPublished: @escaping (JourneyTemplate) -> Void = { _ in }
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
                semesterStartDate: semesterStartDate,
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

                Text("The updated milestone structure is published and affected cohort members have been notified.")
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
