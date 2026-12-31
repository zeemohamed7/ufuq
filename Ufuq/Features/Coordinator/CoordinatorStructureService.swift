//
//  CoordinatorStructureService.swift
//  Ufuq
//
//  Created by Widad Mohamed on 12/12/2026.
//

import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import UfuqModels

// MARK: - Firestore Access Record

private struct StructureCoordinatorAccessRecord: Codable, Sendable {
    let cohortIDs: [String]
}

private struct StructureWritePayload: Codable {
    let id: String?
    let cohortID: String
    let version: Int
    let stages: [JourneyStageDefinition]
    let updatedBy: String?
    let semesterStartDate: Date?
    var updatedAt: Date? = nil
    var changeSummary: String? = nil
    var studentChangeSummary: String? = nil
}

// MARK: - Canonical Seven-Stage CLP Terminology

extension JourneyStage {
    /// Canonical CLP Structure title matching the seven-stage specification.
    var structureTitle: String {
        switch self {
        case .launch:
            return "Project proposal"
        case .orbit:
            return "Biweekly reflection 1"
        case .firstContact:
            return "Biweekly reflection 2"
        case .checkpoint:
            return "Biweekly reflection 3"
        case .alignment:
            return "Biweekly reflection 4"
        case .finalOrbit:
            return "Thesis & ES reflection"
        case .landing:
            return "Demo & viva voce"
        default: return workspaceTitle
        }
    }

    /// Stage name matching `WorkspaceIntegrationViews` (`Launch`, `Orbit`, etc.).
    var structureStageName: String {
        workspaceName
    }

    /// Standard semester offset in days used when seeding a baseline draft template.
    var defaultDaysAfterStart: Int {
        switch self {
        case .launch:
            return 0
        case .orbit:
            return 14
        case .firstContact:
            return 28
        case .checkpoint:
            return 42
        case .alignment:
            return 56
        case .finalOrbit:
            return 70
        case .landing:
            return 84
        default: return 0
        }
    }

    /// Canonical schedule label for each of the seven CLP stages.
    var canonicalScheduleLabel: String {
        switch self {
        case .launch:
            return "Start of semester"
        case .orbit:
            return "Week 2"
        case .firstContact:
            return "Week 4"
        case .checkpoint:
            return "Week 6"
        case .alignment:
            return "Week 8"
        case .finalOrbit:
            return "Final written submissions"
        case .landing:
            return "End of semester"
        default: return "Custom stage"
        }
    }

    var baselineInstructions: String {
        switch self {
        case .launch:
            return "Submit your initial project proposal, learning goals and agreed placement scope for supervisor review in Moodle."
        case .orbit:
            return "Reflect on early project onboarding, initial tasks completed and upcoming sprint priorities."
        case .firstContact:
            return "Document stakeholder communication, early deliverables and evidence of progress."
        case .checkpoint:
            return "Submit midpoint progress reflection and supporting checkpoint evidence in Moodle."
        case .alignment:
            return "Review milestone progress against project objectives and confirm remaining deliverables."
        case .finalOrbit:
            return "Submit final thesis documentation and employability skills reflection for assessment."
        case .landing:
            return "Complete final project demonstration and viva voce presentation with your academic supervisor."
        default: return ""
        }
    }

    var baselineRequiredEvidence: [String] {
        switch self {
        case .launch:
            return ["Project proposal document", "Signed scope summary"]
        case .orbit:
            return ["Biweekly reflection 1 entry"]
        case .firstContact:
            return ["Biweekly reflection 2 entry", "Work sample or meeting notes"]
        case .checkpoint:
            return ["Biweekly reflection 3 entry", "Midpoint checkpoint evidence"]
        case .alignment:
            return ["Biweekly reflection 4 entry"]
        case .finalOrbit:
            return ["Final thesis report", "Employability skills reflection"]
        case .landing:
            return ["Demo presentation slides", "Viva voce readiness checklist"]
        default: return []
        }
    }
}

extension JourneyStageDefinition {
    var structureTitle: String { title ?? stage.structureTitle }

    /// Preserves canonical seven-stage terminology when using standard offsets while reflecting custom day offsets accurately.
    var structureScheduleLabel: String {
        if daysAfterStart == stage.defaultDaysAfterStart {
            return stage.canonicalScheduleLabel
        }
        if daysAfterStart <= 0 {
            return "Start of semester"
        }
        if daysAfterStart % 7 == 0 {
            return "Week \(daysAfterStart / 7)"
        }
        return "Day \(daysAfterStart)"
    }

    func normalizedCopy() -> JourneyStageDefinition {
        let cleanedEvidence = requiredEvidence
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return JourneyStageDefinition(
            stage: stage,
            instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines),
            requiredEvidence: cleanedEvidence,
            daysAfterStart: max(0, daysAfterStart),
            reviewerRole: reviewerRole,
            dueDate: dueDate,
            title: title?.trimmingCharacters(in: .whitespacesAndNewlines),
            submissionRequirements: submissionRequirements?.map {
                StageSubmissionRequirement(title: $0.title.trimmingCharacters(in: .whitespacesAndNewlines), type: $0.type, isRequired: $0.isRequired)
            }.filter { !$0.title.isEmpty }
        )
    }

    func hasSameContent(as other: JourneyStageDefinition) -> Bool {
        let lhs = normalizedCopy()
        let rhs = other.normalizedCopy()
        return lhs.stage == rhs.stage && lhs.title == rhs.title
            && lhs.instructions == rhs.instructions
            && lhs.requiredEvidence == rhs.requiredEvidence
            && lhs.resolvedSubmissionRequirements == rhs.resolvedSubmissionRequirements
            && lhs.hasSameSchedule(as: rhs)
            && lhs.reviewerRole == rhs.reviewerRole
    }

    static var canonicalSevenStages: [JourneyStageDefinition] {
        JourneyStage.defaults.map { stage in
            JourneyStageDefinition(
                stage: stage,
                instructions: stage.baselineInstructions,
                requiredEvidence: stage.baselineRequiredEvidence,
                daysAfterStart: stage.defaultDaysAfterStart,
                reviewerRole: .supervisor
            )
        }
    }
}

// MARK: - Dynamic Diff Summary

struct CoordinatorStructureDiff: Equatable {
    let publishedVersion: Int?
    let draftVersion: Int
    let modifiedStages: Set<JourneyStage>
    let guidanceChangedStages: [JourneyStageDefinition]
    let scheduleChangedStages: [JourneyStageDefinition]
    let orderChanged: Bool
    let stageCountChanged: Bool

    var hasChanges: Bool {
        if publishedVersion == nil {
            return true
        }
        return !modifiedStages.isEmpty || orderChanged || stageCountChanged
    }

    var versionTransitionLabel: String {
        if let publishedVersion {
            return "Template v\(publishedVersion) → v\(draftVersion)"
        }
        return "Initial template → v\(draftVersion)"
    }

    var draftChangesCardSummary: String {
        guard let publishedVersion else {
            return "No published template is active for this cohort yet."
        }

        guard hasChanges else {
            return "Version \(publishedVersion) remains active. Edit stage guidance or adjust stage ordering below to prepare Version \(draftVersion). Existing approvals are retained when publishing."
        }

        let changePhrase = conciseDraftChangePhrase()
        return "Version \(publishedVersion) remains active. Version \(draftVersion) \(changePhrase) Existing approvals are retained when publishing."
    }

    var publicationReviewCardSummary: String {
        guard hasChanges else {
            if let publishedVersion {
                return "No changes differ from Version \(publishedVersion) yet. Update at least one stage before publishing Version \(draftVersion)."
            }
            return "Review all stages before publishing Version \(draftVersion) for new cohort journeys."
        }

        let datesSentence = scheduleChangedStages.isEmpty
            ? "Dates and existing approvals stay the same."
            : "Existing approvals stay the same; updated schedules apply to new journeys only."

        if publishedVersion == nil {
            return "This draft establishes the initial \(draftVersion == 1 ? "Version 1 " : "")CLP stage structure for new journeys. \(datesSentence)"
        }

        let targetPhrase = concisePublicationTargetPhrase()
        return "This draft \(targetPhrase) for new journeys. \(datesSentence)"
    }

    var reviewWhatChangesSummary: String {
        guard hasChanges else {
            return "No stage differences have been introduced relative to the active published version."
        }

        if publishedVersion == nil {
            return "Establishes the initial CLP stage structure, milestone guidance and schedule offsets."
        }

        var parts: [String] = []

        if !guidanceChangedStages.isEmpty {
            let names = Self.formattedList(guidanceChangedStages.map(\.structureTitle))
            parts.append("Updated guidance for \(names).")
        }

        if !scheduleChangedStages.isEmpty {
            let names = Self.formattedList(scheduleChangedStages.map(\.structureTitle))
            parts.append("Updated schedule timing for \(names).")
        } else {
            parts.append("Dates stay the same.")
        }

        if orderChanged {
            parts.append("Stage order updated.")
        }

        return parts.joined(separator: " ")
    }

    let applyToHeadline = "New journeys only"
    let applyToDescription = "Existing active journeys keep their assigned template version."
    let impactDescription = "Existing approvals stay the same."

    // MARK: - Diff Computation

    static func compute(
        publishedTemplate: JourneyTemplate?,
        draftStages: [JourneyStageDefinition]
    ) -> CoordinatorStructureDiff {
        let draftVersion = (publishedTemplate?.version ?? 0) + 1

        guard let publishedTemplate else {
            return CoordinatorStructureDiff(
                publishedVersion: nil,
                draftVersion: draftVersion,
                modifiedStages: Set(draftStages.map(\.stage)),
                guidanceChangedStages: draftStages,
                scheduleChangedStages: [],
                orderChanged: false,
                stageCountChanged: false
            )
        }

        let publishedStages = publishedTemplate.stages
        let publishedByStage = Dictionary(
            publishedStages.enumerated().map { ($0.element.stage, ($0.offset, $0.element)) },
            uniquingKeysWith: { first, _ in first }
        )

        let stageCountChanged = publishedStages.count != draftStages.count
        let orderChanged = publishedStages.map(\.stage) != draftStages.map(\.stage)

        var modified: Set<JourneyStage> = []
        var guidanceChanged: [JourneyStageDefinition] = []
        var scheduleChanged: [JourneyStageDefinition] = []

        for (index, draftStage) in draftStages.enumerated() {
            let normalizedDraft = draftStage.normalizedCopy()
            guard let (publishedIndex, rawPublished) = publishedByStage[draftStage.stage] else {
                modified.insert(draftStage.stage)
                guidanceChanged.append(draftStage)
                continue
            }

            let normalizedPublished = rawPublished.normalizedCopy()
            let guidanceDiffers = normalizedDraft.title != normalizedPublished.title
                || normalizedDraft.instructions != normalizedPublished.instructions
                || normalizedDraft.requiredEvidence != normalizedPublished.requiredEvidence
                || normalizedDraft.resolvedSubmissionRequirements != normalizedPublished.resolvedSubmissionRequirements
                || normalizedDraft.reviewerRole != normalizedPublished.reviewerRole
            let scheduleDiffers = !normalizedDraft.hasSameSchedule(as: normalizedPublished)
            let positionDiffers = index != publishedIndex

            if guidanceDiffers {
                guidanceChanged.append(draftStage)
            }
            if scheduleDiffers {
                scheduleChanged.append(draftStage)
            }
            if guidanceDiffers || scheduleDiffers || positionDiffers {
                modified.insert(draftStage.stage)
            }
        }

        for publishedStage in publishedStages where !draftStages.contains(where: { $0.stage == publishedStage.stage }) {
            modified.insert(publishedStage.stage)
        }

        return CoordinatorStructureDiff(
            publishedVersion: publishedTemplate.version,
            draftVersion: draftVersion,
            modifiedStages: modified,
            guidanceChangedStages: guidanceChanged,
            scheduleChangedStages: scheduleChanged,
            orderChanged: orderChanged,
            stageCountChanged: stageCountChanged
        )
    }

    // MARK: - Phrase Formatting

    private func conciseDraftChangePhrase() -> String {
        if guidanceChangedStages.count == 1 && scheduleChangedStages.isEmpty && !orderChanged {
            let stage = guidanceChangedStages[0]
            return "updates \(stage.structureTitle)."
        }
        var clauses: [String] = []
        if !guidanceChangedStages.isEmpty {
            let names = Self.formattedList(guidanceChangedStages.map(\.structureTitle))
            clauses.append("updates guidance for \(names)")
        }
        if !scheduleChangedStages.isEmpty {
            let names = Self.formattedList(scheduleChangedStages.map(\.structureTitle))
            clauses.append("adjusts schedule timing for \(names)")
        }
        if orderChanged {
            clauses.append("reorders CLP stages")
        }
        if clauses.isEmpty {
            return "updates the CLP stage structure."
        }
        return Self.formattedList(clauses) + "."
    }

    private func concisePublicationTargetPhrase() -> String {
        if guidanceChangedStages.count == 1 && scheduleChangedStages.isEmpty && !orderChanged {
            let stage = guidanceChangedStages[0]
            return "updates \(stage.structureTitle)"
        }
        var clauses: [String] = []
        if !guidanceChangedStages.isEmpty {
            clauses.append("updates milestone guidance")
        }
        if !scheduleChangedStages.isEmpty {
            clauses.append("updates stage dates")
        }
        if orderChanged {
            clauses.append("reorders stages")
        }
        if clauses.isEmpty {
            return "updates the CLP structure"
        }
        return Self.formattedList(clauses)
    }

    private static func formattedList(_ items: [String]) -> String {
        switch items.count {
        case 0:
            return ""
        case 1:
            return items[0]
        case 2:
            return "\(items[0]) and \(items[1])"
        default:
            let head = items.dropLast().joined(separator: ", ")
            return "\(head) and \(items[items.count - 1])"
        }
    }
}

// MARK: - Snapshot & Errors

struct CoordinatorStructureSnapshot {
    let retrievedAt: Date
    let primaryCohortID: String?
    let grantedCohortIDs: [String]
    let programmeTitle: String
    let publishedTemplate: JourneyTemplate?
    let initialDraftStages: [JourneyStageDefinition]
    let stageDueDates: [JourneyStage: Date]
    let activeJourneysCount: Int
    let lastSavedAt: Date?
    var draftStartDate: Date?
    var warnings: [String] = []
    let selectableScopes: [CoordinatorStructureScope]
    var publishedVersions: [JourneyTemplate] = []

    var draftVersion: Int {
        (publishedTemplate?.version ?? 0) + 1
    }

    func headerSubtitle(stageCount: Int) -> String {
        "\(programmeTitle) · \(Self.stageCountDescription(stageCount))"
    }

    static func stageCountDescription(_ count: Int) -> String {
        let word: String
        switch count {
        case 1: word = "One"
        case 2: word = "Two"
        case 3: word = "Three"
        case 4: word = "Four"
        case 5: word = "Five"
        case 6: word = "Six"
        case 7: word = "Seven"
        case 8: word = "Eight"
        case 9: word = "Nine"
        case 10: word = "Ten"
        default: word = "\(count)"
        }
        return "\(word)-stage structure"
    }
}

struct CoordinatorStructureScope: Identifiable, Hashable {
    let id: String
    let cohortID: String
    let programmeID: String
    let programmeName: String
    let cohortName: String
    let academicYear: String
    let isActive: Bool
}

enum CoordinatorStructureError: LocalizedError {
    case missingCohortScope
    case emptyStages
    case earlyDeadline(String)
    case unorderedDeadline(String, String)
    case emptyStageInstructions(stageTitle: String)
    case noChangesToPublish
    case scopeAcknowledgementRequired
    case draftPersistenceUnavailable
    case publicationBackendUnavailable

    var errorDescription: String? {
        switch self {
        case .missingCohortScope:
            return "No authorized cohort scope was found for your coordinator account."
        case .unorderedDeadline(let earlier, let later):
            return "Set the due date for \(later) after \(earlier), or reorder the stages."
        case .earlyDeadline(let title):
            return "Choose a due date for \(title) on or after the semester start."
        case .emptyStages:
            return "A CLP structure template must include at least one stage."
        case .emptyStageInstructions(let stageTitle):
            return "Enter guidance instructions for \(stageTitle) before saving or publishing."
        case .noChangesToPublish:
            return "Make at least one change to the draft structure before publishing a new template version."
        case .scopeAcknowledgementRequired:
            return "Confirm that you reviewed the affected cohort and publication scope before publishing."
        case .draftPersistenceUnavailable:
            return "Persistent draft saving is not connected to a backend service yet. Under Firestore security rules, journeyTemplates documents are read-only to client devices and unpublished drafts cannot be stored or read directly from the app. Your edits remain available during this session."
        case .publicationBackendUnavailable:
            return "Template publication is not connected to a trusted backend service yet. Firestore security rules restrict journeyTemplates writes to server operations so published template versions remain immutable and existing active journeys keep their assigned version."
        }
    }
}

// MARK: - Coordinator Structure Service

@MainActor
final class CoordinatorStructureService {
    private let projectService = FirebaseProjectService()

    func fetchSnapshot(uid: String, cohortID requestedCohortID: String? = nil) async throws -> CoordinatorStructureSnapshot {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }

        let grantedCohorts = try await fetchGrantedCohorts(uid: uid)
        let scopes = try await fetchScopes(cohortIDs: grantedCohorts)
        var warnings: [String] = []

        let primaryCohortID = requestedCohortID.flatMap { grantedCohorts.contains($0) ? $0 : nil }
            ?? grantedCohorts.first
        let programmeTitleFromCohort = scopes.first { $0.cohortID == primaryCohortID }?.programmeName
        var cohortProjects: [Project] = []
        var publishedVersions: [JourneyTemplate] = []
        var activePublishedTemplate: JourneyTemplate?
        var draft: StructureWritePayload?
        if let id = primaryCohortID {
            let db = Firestore.firestore()
            let result = try await db.collection("journeyTemplates")
                .whereField("cohortID", isEqualTo: id)
                .getDocuments(source: .server)
            let templates = try result.documents.compactMap { document -> JourneyTemplate? in
                guard document.get("publishedAt") is Timestamp else { return nil }
                let template = try FirebaseProjectService.decodeStructure(JourneyTemplate.self, data: document.data())
                guard template.cohortID == id, template.id == document.documentID,
                      template.publishedAt != nil, template.version > 0, !template.stages.isEmpty else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                return template
            }
            publishedVersions = templates.sorted { $0.version > $1.version }
            activePublishedTemplate = publishedVersions.first
            let saved = try await db.collection("journeyTemplateDrafts").document(id).getDocument(source: .server)
            if let data = saved.data() {
                let candidate = try FirebaseProjectService.decodeStructure(StructureWritePayload.self, data: data)
                guard candidate.cohortID == id, !candidate.stages.isEmpty,
                      candidate.version <= (activePublishedTemplate?.version ?? 0) + 1 else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                if JourneyTemplate.canRestoreDraft(cohortID: candidate.cohortID, version: candidate.version,
                                                    selected: id, published: activePublishedTemplate) {
                    draft = candidate
                }
            }
            do {
                cohortProjects = try await projectService.projects(cohortID: id)
            } catch {
                warnings.append("Project dates could not be verified.")
            }
        }

        // Load authorized milestones for active projects in the primary cohort to surface actual stage due dates.
        var cohortMilestones: [Milestone] = []
        let activeCohortProjects = cohortProjects.filter { $0.status == .active }
        for project in activeCohortProjects {
            do {
                let projectMilestones = try await projectService.milestones(
                    projectID: project.id,
                    uid: uid,
                    role: .coordinator
                )
                cohortMilestones.append(contentsOf: projectMilestones)
            } catch {
                warnings.append("Milestone due dates for \"\(project.title)\" could not be verified.")
            }
        }

        let now = Date()
        let stageDueDates = Self.resolveStageDueDates(from: cohortMilestones, now: now)
        let programmeTitle = programmeTitleFromCohort ?? primaryCohortID ?? activePublishedTemplate?.cohortID ?? "CLP cohort"

        let seedStages: [JourneyStageDefinition]
        if let activePublishedTemplate, !activePublishedTemplate.stages.isEmpty {
            seedStages = activePublishedTemplate.stages
        } else {
            seedStages = JourneyStageDefinition.canonicalSevenStages
        }

        return CoordinatorStructureSnapshot(
            retrievedAt: now,
            primaryCohortID: primaryCohortID ?? activePublishedTemplate?.cohortID,
            grantedCohortIDs: grantedCohorts,
            programmeTitle: programmeTitle,
            publishedTemplate: activePublishedTemplate,
            initialDraftStages: draft?.stages ?? seedStages,
            stageDueDates: stageDueDates,
            activeJourneysCount: activeCohortProjects.count,
            lastSavedAt: draft?.updatedAt,
            draftStartDate: draft?.semesterStartDate ?? activePublishedTemplate?.semesterStartDate,
            warnings: Array(Set(warnings)).sorted(),
            selectableScopes: scopes,
            publishedVersions: publishedVersions
        )
    }

    func saveDraft(
        cohortID: String?,
        draftVersion: Int,
        stages: [JourneyStageDefinition],
        semesterStartDate: Date?
    ) async throws -> Date {
        try validateStages(cohortID: cohortID, stages: stages, semesterStartDate: semesterStartDate)
        guard draftVersion >= 1 else {
            throw CoordinatorStructureError.emptyStages
        }

        guard let cohortID else { throw CoordinatorStructureError.missingCohortScope }
        var data = try Firestore.Encoder().encode(StructureWritePayload(id: nil, cohortID: cohortID, version: draftVersion, stages: stages, updatedBy: Auth.auth().currentUser?.uid, semesterStartDate: semesterStartDate))
        data["updatedAt"] = FieldValue.serverTimestamp()
        try await Firestore.firestore().collection("journeyTemplateDrafts").document(cohortID).setData(data)
        return Date()
    }

    func publishDraft(
        cohortID: String?,
        publishedTemplate: JourneyTemplate?,
        draftVersion: Int,
        stages: [JourneyStageDefinition],
        semesterStartDate: Date?,
        acknowledgedScope: Bool
    ) async throws -> (template: JourneyTemplate, failedNotifications: Int) {
        try validateStages(cohortID: cohortID, stages: stages, semesterStartDate: semesterStartDate)

        guard acknowledgedScope else {
            throw CoordinatorStructureError.scopeAcknowledgementRequired
        }

        let diff = CoordinatorStructureDiff.compute(
            publishedTemplate: publishedTemplate,
            draftStages: stages
        )
        let semesterDateChanged = semesterStartDate != publishedTemplate?.semesterStartDate
        guard (diff.hasChanges || semesterDateChanged), draftVersion == (publishedTemplate?.version ?? 0) + 1,
              publishedTemplate == nil || publishedTemplate?.cohortID == cohortID else {
            throw CoordinatorStructureError.noChangesToPublish
        }

        guard let cohortID else { throw CoordinatorStructureError.missingCohortScope }
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else {
            throw NSError(domain: "CoordinatorStructure", code: 401,
                          userInfo: [NSLocalizedDescriptionKey: "Sign in again to publish CLP structure changes."])
        }

        let db = Firestore.firestore()
        let cohortLabel = await fetchCohortLabel(cohortID: cohortID, in: db)
        let summaries = Self.makeNotificationSummaries(
            publishedTemplate: publishedTemplate,
            draftStages: stages,
            draftVersion: draftVersion,
            semesterStartDate: semesterStartDate,
            diff: diff,
            cohortLabel: cohortLabel
        )

        let id = "\(cohortID)_v\(draftVersion)"
        var data = try Firestore.Encoder().encode(StructureWritePayload(
            id: id,
            cohortID: cohortID,
            version: draftVersion,
            stages: stages,
            updatedBy: nil,
            semesterStartDate: semesterStartDate,
            changeSummary: summaries.supervisor,
            studentChangeSummary: summaries.student
        ))
        let timestamp = FieldValue.serverTimestamp()
        data["publishedAt"] = timestamp

        let targets = try await fetchNotificationTargets(
            cohortID: cohortID,
            publisherUID: uid,
            templateID: id,
            summaries: summaries,
            in: db
        )

        // Commit the published template and coordinator confirmation atomically first
        // so rule or recipient checks never leave a partial template publish.
        let publishBatch = db.batch()
        publishBatch.setData(data, forDocument: db.collection("journeyTemplates").document(id))
        let coordinatorNoteID = "\(id)_coordinator"
        publishBatch.setData([
            "id": coordinatorNoteID,
            "recipientID": uid,
            "title": "CLP structure published",
            "message": "CLP Structure Version \(draftVersion) published successfully.",
            "destination": NotificationDestination.clpStructure.rawValue,
            "recordID": id,
            "createdAt": timestamp,
            "readAt": NSNull()
        ], forDocument: db.collection("users").document(uid).collection("notifications").document(coordinatorNoteID))
        try await publishBatch.commit()

        let failures = await sendNotificationBatches(targets, templateID: id, in: db)

        let template = JourneyTemplate(
            id: id,
            cohortID: cohortID,
            version: draftVersion,
            stages: stages,
            publishedAt: Date(),
            semesterStartDate: semesterStartDate,
            changeSummary: summaries.supervisor,
            studentChangeSummary: summaries.student
        )
        return (template, failures)
    }

    private struct CLPNotificationTarget {
        let recipientID: String
        let notificationID: String
        let message: String
        let lookupCost: Int
    }

    private static let maximumNotificationLookupBudgetPerBatch = 12

    private static func clampedSummary(_ text: String) -> String {
        let singleLine = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard singleLine.count > 235 else { return singleLine }
        return String(singleLine.prefix(232)).trimmingCharacters(in: .whitespacesAndNewlines) + "..."
    }

    private static func makeNotificationSummaries(
        publishedTemplate: JourneyTemplate?,
        draftStages: [JourneyStageDefinition],
        draftVersion: Int,
        semesterStartDate: Date?,
        diff: CoordinatorStructureDiff,
        cohortLabel: String
    ) -> (supervisor: String, student: String) {
        guard let publishedTemplate else {
            return (
                clampedSummary("Initial CLP structure (v\(draftVersion)) published for \(cohortLabel)."),
                clampedSummary("Your CLP structure (v\(draftVersion)) for upcoming journeys in \(cohortLabel) is now available.")
            )
        }

        let publishedStageKeys = Set(publishedTemplate.stages.map(\.stage))
        let draftStageKeys = Set(draftStages.map(\.stage))
        let addedStages = draftStages.filter { !publishedStageKeys.contains($0.stage) }
        let removedStages = publishedTemplate.stages.filter { !draftStageKeys.contains($0.stage) }

        if !addedStages.isEmpty && removedStages.isEmpty && diff.scheduleChangedStages.isEmpty {
            if addedStages.count == 1 {
                let stageTitle = addedStages[0].structureTitle
                return (
                    clampedSummary("A new \(stageTitle.lowercased()) stage has been added to \(cohortLabel) (v\(draftVersion))."),
                    clampedSummary("A new stage (\(stageTitle)) was added to your upcoming CLP structure (v\(draftVersion)).")
                )
            }
            let names = Self.formattedStageNames(addedStages.map(\.structureTitle))
            return (
                clampedSummary("New stages (\(names)) were added to \(cohortLabel) (v\(draftVersion))."),
                clampedSummary("New stages (\(names)) were added to your upcoming CLP structure (v\(draftVersion)).")
            )
        }

        if diff.scheduleChangedStages.count == 1 && addedStages.isEmpty && removedStages.isEmpty && !diff.orderChanged {
            let stage = diff.scheduleChangedStages[0]
            if let dueDate = stage.dueDate {
                let dateText = dueDate.formatted(.dateTime.day().month(.wide))
                return (
                    clampedSummary("\(cohortLabel) (v\(draftVersion)): \(stage.structureTitle) deadline changed to \(dateText)."),
                    clampedSummary("Your \(stage.structureTitle.lowercased()) deadline has changed to \(dateText) (v\(draftVersion)).")
                )
            }
            return (
                clampedSummary("\(cohortLabel) (v\(draftVersion)): \(stage.structureTitle) schedule changed to \(stage.structureScheduleLabel)."),
                clampedSummary("Your \(stage.structureTitle.lowercased()) schedule changed to \(stage.structureScheduleLabel) (v\(draftVersion)).")
            )
        }

        let changeDescription: String
        if diff.hasChanges {
            changeDescription = diff.reviewWhatChangesSummary
        } else if let semesterStartDate {
            let dateText = semesterStartDate.formatted(.dateTime.day().month(.wide).year())
            changeDescription = "Semester start date updated to \(dateText)."
        } else {
            changeDescription = "Semester schedule updated."
        }

        return (
            clampedSummary("\(cohortLabel) (v\(draftVersion)): \(changeDescription)"),
            clampedSummary("Upcoming CLP structure (v\(draftVersion)): \(changeDescription)")
        )
    }

    private static func formattedStageNames(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default: return "\(items.dropLast().joined(separator: ", ")) and \(items[items.count - 1])"
        }
    }

    private func fetchCohortLabel(cohortID: String, in db: Firestore) async -> String {
        guard let doc = try? await db.collection("cohorts").document(cohortID).getDocument(source: .server),
              let name = (doc.data()?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            return cohortID
        }
        return name
    }

    private func fetchNotificationTargets(
        cohortID: String,
        publisherUID: String,
        templateID: String,
        summaries: (supervisor: String, student: String),
        in db: Firestore
    ) async throws -> [CLPNotificationTarget] {
        let supervisorSnap = try await db.collection("supervisorParticipations")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)
        var seenSupervisors: Set<String> = []
        var targets: [CLPNotificationTarget] = []
        for doc in supervisorSnap.documents {
            guard doc.get("status") as? String == "active",
                  let supervisorID = doc.get("supervisorID") as? String,
                  !supervisorID.isEmpty,
                  supervisorID != publisherUID,
                  doc.documentID == "\(supervisorID)_\(cohortID)",
                  seenSupervisors.insert(supervisorID).inserted else { continue }
            targets.append(CLPNotificationTarget(
                recipientID: supervisorID,
                notificationID: "\(templateID)_supervisor",
                message: summaries.supervisor,
                lookupCost: 1
            ))
        }

        let enrollmentSnap = try await db.collection("studentEnrollments")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)
        let cohortProjects = try await projectService.projects(cohortID: cohortID)
        // New CLP versions apply only to new journeys; skip students with existing placements.
        let existingJourneyStudents = Set(cohortProjects.flatMap(\.studentIDs))

        var seenStudents: Set<String> = []
        for doc in enrollmentSnap.documents {
            guard doc.get("status") as? String == "active",
                  let studentID = doc.get("studentID") as? String,
                  !studentID.isEmpty,
                  studentID != publisherUID,
                  doc.documentID == "\(studentID)_\(cohortID)",
                  !existingJourneyStudents.contains(studentID),
                  seenStudents.insert(studentID).inserted else { continue }
            targets.append(CLPNotificationTarget(
                recipientID: studentID,
                notificationID: "\(templateID)_student",
                message: summaries.student,
                lookupCost: 2
            ))
        }
        return targets
    }

    private func sendNotificationBatches(
        _ targets: [CLPNotificationTarget],
        templateID: String,
        in db: Firestore
    ) async -> Int {
        var failures = 0
        var chunks: [[CLPNotificationTarget]] = []
        var current: [CLPNotificationTarget] = []
        var currentCost = 0
        for target in targets {
            if !current.isEmpty && currentCost + target.lookupCost > Self.maximumNotificationLookupBudgetPerBatch {
                chunks.append(current)
                current = []
                currentCost = 0
            }
            current.append(target)
            currentCost += target.lookupCost
        }
        if !current.isEmpty { chunks.append(current) }

        func notificationData(_ target: CLPNotificationTarget) -> [String: Any] {
            [
                "id": target.notificationID,
                "recipientID": target.recipientID,
                "title": "CLP structure updated",
                "message": target.message,
                "destination": NotificationDestination.clpStructure.rawValue,
                "recordID": templateID,
                "createdAt": FieldValue.serverTimestamp(),
                "readAt": NSNull()
            ]
        }

        for chunk in chunks {
            do {
                let batch = db.batch()
                for target in chunk {
                    let ref = db.collection("users").document(target.recipientID)
                        .collection("notifications").document(target.notificationID)
                    batch.setData(notificationData(target), forDocument: ref)
                }
                try await batch.commit()
            } catch {
                // Retry individually so a concurrent offer acceptance for one student does not drop others.
                for target in chunk {
                    let ref = db.collection("users").document(target.recipientID)
                        .collection("notifications").document(target.notificationID)
                    do {
                        try await ref.setData(notificationData(target))
                    } catch {
                        failures += 1
                    }
                }
            }
        }
        return failures
    }

    // MARK: - Validation

    static func scheduleError(_ stages: [JourneyStageDefinition], start: Date?) -> CoordinatorStructureError? {
        if let early = stages.first(where: { JourneyStageDefinition.isDueBeforeSemester($0.dueDate, start: start) }) {
            return .earlyDeadline(early.structureTitle)
        }
        if let conflict = JourneyStageDefinition.firstDeadlineConflict(in: stages) {
            return .unorderedDeadline(conflict.earlier.structureTitle, conflict.later.structureTitle)
        }
        return nil
    }

    private func validateStages(
        cohortID: String?,
        stages: [JourneyStageDefinition],
        semesterStartDate: Date?
    ) throws {
        let trimmedCohort = cohortID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedCohort.isEmpty else {
            throw CoordinatorStructureError.missingCohortScope
        }
        guard !stages.isEmpty else {
            throw CoordinatorStructureError.emptyStages
        }
        if let error = Self.scheduleError(stages, start: semesterStartDate) { throw error }
        for stageDef in stages {
            if let fields = stageDef.submissionRequirements, fields.first?.isRequired != nil,
               fields.count > 8 || fields.contains(where: { $0.title.count > 200 }) {
                throw NSError(domain: "CLPStructure", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Use at most 8 fields with labels of 200 characters or fewer."])
            }
            let trimmedInstructions = stageDef.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedInstructions.isEmpty else {
                throw CoordinatorStructureError.emptyStageInstructions(stageTitle: stageDef.structureTitle)
            }
        }
    }

    // MARK: - Firestore Queries

    private func fetchGrantedCohorts(uid: String) async throws -> [String] {
        let snapshot = try await Firestore.firestore()
            .collection("coordinatorAccess")
            .document(uid)
            .getDocument(source: .server)

        guard snapshot.exists else { return [] }
        let record = try snapshot.data(as: StructureCoordinatorAccessRecord.self)
        var seen: Set<String> = []
        var ordered: [String] = []
        for raw in record.cohortIDs {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                ordered.append(trimmed)
            }
        }
        return ordered
    }

    private func fetchScopes(cohortIDs: [String]) async throws -> [CoordinatorStructureScope] {
        var scopes: [CoordinatorStructureScope] = []
        for cohortID in cohortIDs {
            let cohort = try await Firestore.firestore().collection("cohorts").document(cohortID).getDocument(source: .server)
            guard let data = cohort.data(), let programmeID = data["programmeID"] as? String else { continue }
            let programme = try await Firestore.firestore().collection("programmes").document(programmeID).getDocument(source: .server)
            let programmeName = programme.data()?["name"] as? String ?? programmeID
            scopes.append(CoordinatorStructureScope(
                id: cohortID,
                cohortID: cohortID,
                programmeID: programmeID,
                programmeName: programmeName,
                cohortName: data["name"] as? String ?? "Cohort \(cohortID)",
                academicYear: data["academicYear"] as? String ?? "",
                isActive: data["isActive"] as? Bool ?? false
            ))
        }
        return scopes
    }

    // MARK: - Derivation Helpers

    private static func resolveStageDueDates(
        from milestones: [Milestone],
        now: Date
    ) -> [JourneyStage: Date] {
        var result: [JourneyStage: Date] = [:]
        let applicable = milestones.filter { $0.status != .notApplicable && $0.dueAt != nil }
        let grouped = Dictionary(grouping: applicable, by: \.stage)

        for (stage, items) in grouped {
            let dates = items.compactMap(\.dueAt).sorted()
            guard !dates.isEmpty else { continue }
            // Prefer the earliest upcoming deadline for that stage, or the latest observed deadline if all are past.
            if let upcoming = dates.first(where: { $0 >= now }) {
                result[stage] = upcoming
            } else if let latestPast = dates.last {
                result[stage] = latestPast
            }
        }
        return result
    }

    private static func makeProgrammeTitle(
        profiles: [StudentProfile],
        primaryCohortID: String?,
        templateCohortID: String?
    ) -> String {
        var counts: [String: Int] = [:]
        for profile in profiles {
            let trimmed = profile.programme.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                counts[trimmed, default: 0] += 1
            }
        }

        if !counts.isEmpty {
            let ordered = counts.sorted {
                if $0.value != $1.value {
                    return $0.value > $1.value
                }
                return $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending
            }
            if counts.count == 1, let primary = ordered.first?.key {
                return primary
            }
            if let primary = ordered.first?.key {
                return "\(primary) +\(counts.count - 1)"
            }
        }

        if let cohort = primaryCohortID ?? templateCohortID, !cohort.isEmpty {
            return cohort
        }

        return "CLP cohort"
    }
}

// MARK: - DEBUG Preview Fixtures

#if DEBUG
extension CoordinatorStructureSnapshot {
    /// Preview fixture matching the Figma CLP Structure Editor (`Published · v2`, `Draft · v3` with updated checkpoint guidance).
    static var previewPopulated: CoordinatorStructureSnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let year = calendar.component(.year, from: Date())
        let oct15 = calendar.date(from: DateComponents(year: year, month: 10, day: 15, hour: 9, minute: 0)) ?? Date()
        let oct19 = calendar.date(from: DateComponents(year: year, month: 10, day: 19, hour: 8, minute: 15)) ?? Date()
        let oct22 = calendar.date(from: DateComponents(year: year, month: 10, day: 22, hour: 23, minute: 59)) ?? Date()

        let publishedStages = JourneyStageDefinition.canonicalSevenStages
        var draftStages = publishedStages
        if let checkpointIndex = draftStages.firstIndex(where: { $0.stage == .checkpoint }) {
            draftStages[checkpointIndex].instructions = "Submit midpoint reflection with annotated Moodle artefacts, supervisor check-in summary and verified milestone evidence."
            draftStages[checkpointIndex].requiredEvidence = [
                "Biweekly reflection 3 entry",
                "Annotated midpoint checkpoint evidence",
                "Supervisor check-in summary"
            ]
        }

        let publishedTemplate = JourneyTemplate(
            id: "bict-clp-v2",
            cohortID: "BICT-CLP",
            version: 2,
            stages: publishedStages,
            publishedAt: oct15
        )

        return CoordinatorStructureSnapshot(
            retrievedAt: oct19,
            primaryCohortID: "BICT-CLP",
            grantedCohortIDs: ["BICT-CLP"],
            programmeTitle: "Bachelor of ICT",
            publishedTemplate: publishedTemplate,
            initialDraftStages: draftStages,
            stageDueDates: [.checkpoint: oct22],
            activeJourneysCount: 28,
            lastSavedAt: oct19,
            warnings: [],
            selectableScopes: []
        )
    }

    static var previewNoPublishedTemplate: CoordinatorStructureSnapshot {
        CoordinatorStructureSnapshot(
            retrievedAt: Date(),
            primaryCohortID: "BICT-CLP",
            grantedCohortIDs: ["BICT-CLP"],
            programmeTitle: "Bachelor of ICT",
            publishedTemplate: nil,
            initialDraftStages: JourneyStageDefinition.canonicalSevenStages,
            stageDueDates: [:],
            activeJourneysCount: 0,
            lastSavedAt: nil,
            warnings: [],
            selectableScopes: []
        )
    }
}
#endif
