//
//  CoordinatorStructureDetailViews.swift
//  Ufuq
//
//  Created by Widad Mohamed on 12/12/2026.
//

import SwiftUI
import UfuqModels


struct StructureDateField: View {
    let title: String
    @Binding var date: Date?
    var allowedDates: ClosedRange<Date> = Date.distantPast...Date.distantFuture
    @State private var choosing = false
    @State private var selection = Date()

    var body: some View {
        Button {
            selection = min(max(date ?? Date(), allowedDates.lowerBound), allowedDates.upperBound)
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
                DatePicker(title, selection: $selection, in: allowedDates, displayedComponents: .date)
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
    let semesterStartDate: Date?
    let previousDue: Date?
    let nextDue: Date?
}

struct StructureStageEditorSheet: View {
    let payload: StructureStageEditorPayload
    let onApply: (JourneyStageDefinition) -> Void
    let onDelete: () -> Void
    @State private var confirmingDelete = false
    @State private var confirmingDiscard = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var stageTitle: String
    @State private var instructions: String
    @State private var evidenceItems: [StageSubmissionRequirement]
    @State private var newEvidenceText = ""
    @State private var newEvidenceType: StageSubmissionType = .pdf
    @State private var addingDeliverable = false
    @State private var newEvidenceOptional = false
    @State private var daysAfterStart: Int
    @State private var dueDate: Date?
    @State private var validationMessage: String?

    init(
        payload: StructureStageEditorPayload,
        onDelete: @escaping () -> Void,
        onApply: @escaping (JourneyStageDefinition) -> Void
    ) {
        self.payload = payload
        self.onApply = onApply
        self.onDelete = onDelete
        self._stageTitle = State(initialValue: payload.stageDefinition.structureTitle)
        self._instructions = State(initialValue: payload.stageDefinition.instructions)
        self._evidenceItems = State(initialValue: payload.stageDefinition.resolvedSubmissionRequirements)
        self._daysAfterStart = State(initialValue: max(0, payload.stageDefinition.daysAfterStart))
        self._dueDate = State(initialValue: payload.stageDefinition.dueDate)
    }

    private var allowedDates: ClosedRange<Date>? {
        let calendar = Calendar.current
        let start = payload.semesterStartDate.map { calendar.startOfDay(for: $0) } ?? .distantPast
        let after = payload.previousDue.flatMap {
            calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0))
        } ?? .distantPast
        let end = payload.nextDue.map { calendar.startOfDay(for: $0).addingTimeInterval(-1) } ?? .distantFuture
        let lower = max(start, after)
        return lower <= end ? lower...end : nil
    }

    private var invalidDeadline: Bool {
        guard let dueDate else { return false }
        return allowedDates?.contains(Calendar.current.startOfDay(for: dueDate)) != true
    }

    private var hasChanges: Bool {
        let original = payload.stageDefinition
        return payload.isEditable && (stageTitle != original.structureTitle ||
            instructions != original.instructions || evidenceItems != original.resolvedSubmissionRequirements ||
            daysAfterStart != max(0, original.daysAfterStart) || dueDate != original.dueDate ||
            !newEvidenceText.isEmpty || newEvidenceOptional || newEvidenceType != .pdf)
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
                        if hasChanges { confirmingDiscard = true } else { dismiss() }
                    }
                }
                if payload.isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Apply") {
                            applyChanges()
                        }
                        .disabled(invalidDeadline)
                        .fontWeight(.semibold)
                    }
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .ufuqConfirmation("Discard stage changes?", isPresented: $confirmingDiscard, cancelTitle: "Keep editing") {
            Button("Discard changes", role: .destructive) { dismiss() }
        } message: {
            Text("Your edits haven’t been applied to the draft.")
        }
        .ufuqConfirmation("Delete stage?", isPresented: $confirmingDelete, cancelTitle: "Keep stage") {
            Button("Delete stage", role: .destructive) {
                onDelete()
                dismiss()
            }
        } message: {
            Text("Remove \(payload.stageDefinition.structureTitle) from this draft? Any unapplied edits to this stage will be lost.")
        }
    }

    private var editableStageContainer: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            editableGuidanceCard
            editableEvidenceCard
            editableScheduleCard
            if payload.totalCount > 1 {
                Button(role: .destructive) { confirmingDelete = true } label: {
                    Label("Delete stage", systemImage: "trash")
                }
                .buttonStyle(UfuqDestructiveButtonStyle())
            }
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
            .onChange(of: instructions) { _, _ in
                validationMessage = nil
            }
        }
    }

    private var editableEvidenceCard: some View {
        UfuqGlassCard {
            HStack {
                Text("What to submit").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("\(evidenceItems.count)/8").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            }
            Text("Add each deliverable, then choose how students should submit it.")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            if evidenceItems.isEmpty {
                Text("No deliverables yet. Tap Add deliverable to create one.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
            ForEach(Array(evidenceItems.enumerated()), id: \.offset) { index, item in
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Deliverable \(index + 1)").font(.caption.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
                        Spacer()
                        Button(role: .destructive) { evidenceItems.remove(at: index) } label: {
                            Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(item.title)")
                    }
                    deliverableName($evidenceItems[index].title)
                    submissionFormat(for: item.title, selection: $evidenceItems[index].type)
                    Toggle("Optional deliverable", isOn: $evidenceItems[index].optional)
                        .font(.subheadline).tint(UfuqTheme.action)
                }
                .padding(12)
                .ufuqGlass(radius: 16)
            }
            if addingDeliverable {
                VStack(alignment: .leading, spacing: 12) {
                    Text("New deliverable").font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    deliverableName($newEvidenceText)
                    submissionFormat(for: newEvidenceText, selection: $newEvidenceType)
                    Toggle("Optional deliverable", isOn: $newEvidenceOptional)
                        .font(.subheadline).tint(UfuqTheme.action)
                    VStack(spacing: 10) {
                        Button { appendEvidenceItem() } label: {
                            Label("Save deliverable", systemImage: "checkmark")
                        }
                        .buttonStyle(UfuqActionButtonStyle(emphasis: .primary))
                        .disabled(newEvidenceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || evidenceItems.count >= 8)
                        Button("Cancel") { cancelNewDeliverable() }
                            .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(UfuqTheme.action.opacity(0.45))
                                    .allowsHitTesting(false)
                            }
                    }
                }
                .padding(12)
                .ufuqGlass(radius: 16, tint: UfuqTheme.action.opacity(0.08))
            } else {
                Button { addingDeliverable = true } label: {
                    Label("Add deliverable", systemImage: "plus.circle")
                }
                .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
                .disabled(evidenceItems.count >= 8)
            }
            Text("Up to 8 deliverables. Students combine all PDF deliverables into one PDF upload.")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private func deliverableName(_ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Deliverable name").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            TextField("e.g. Project proposal document", text: text)
                .font(.subheadline).textInputAutocapitalization(.sentences)
                .padding(12).frame(minHeight: 44)
                .background(UfuqTheme.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Deliverable name")
        }
    }

    private func submissionFormat(for name: String, selection: Binding<StageSubmissionType>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("How students submit this deliverable")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            Picker("Submission format for \(name.isEmpty ? "new deliverable" : name)", selection: selection) {
                Text("Text response").tag(StageSubmissionType.text)
                Text("PDF upload").tag(StageSubmissionType.pdf)
            }
            .pickerStyle(.segmented)
        }
    }

    private func cancelNewDeliverable() {
        newEvidenceText = ""
        newEvidenceType = .pdf
        newEvidenceOptional = false
        addingDeliverable = false
    }

    private var editableScheduleCard: some View {
        UfuqGlassCard {
            Text("When it’s due")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if let allowedDates {
                StructureDateField(title: "Due date", date: $dueDate, allowedDates: allowedDates)
                    .font(.subheadline.weight(.semibold))
                if invalidDeadline {
                    Label("Choose a date within the allowed range.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                }
                if allowedDates.lowerBound != .distantPast {
                    Text("Earliest date · \(allowedDates.lowerBound.formatted(date: .abbreviated, time: .omitted))")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
                if allowedDates.upperBound != .distantFuture {
                    Text("Latest date · \(allowedDates.upperBound.formatted(date: .abbreviated, time: .omitted))")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
            } else {
                Label("No available day. Change a neighbouring deadline or reorder the stages first.",
                      systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            }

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
        evidenceItems.append(StageSubmissionRequirement(title: trimmed, type: newEvidenceType, isRequired: !newEvidenceOptional))
        cancelNewDeliverable()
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
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .primary))
                    .disabled(!hasReviewedScope || !hasPublishableChanges || isPublishing)

                    Button {
                        dismiss()
                    } label: {
                        Text("Continue editing")
                    }
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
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

    var body: some View {
        UfuqConfirmationOverlay(title: "Draft saved",
                                message: "Your work is saved and has not been submitted or published.",
                                actionTitle: "Continue Editing", action: onContinueEditing)

    }
}

// MARK: - 4. CLP Structure Published Confirmation Overlay

struct StructurePublishedConfirmationOverlay: View {
    var failedNotifications = 0
    let onDone: () -> Void

    var body: some View {
        UfuqConfirmationOverlay(title: "CLP structure published",
                                message: failedNotifications > 0
                                    ? "The changes are live. Couldn’t confirm delivery of \(failedNotifications) \(failedNotifications == 1 ? "notification" : "notifications"). Let the cohort know separately."
                                    : "The updated milestone structure is live.",
                                actionTitle: "Done", action: onDone)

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
