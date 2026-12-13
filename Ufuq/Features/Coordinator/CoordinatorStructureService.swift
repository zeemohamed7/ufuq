//
//  CoordinatorStructureService.swift
//  Ufuq
//
//  Created by Widad Mohamed on 12/12/2026.
//

import FirebaseFirestore
import Foundation
import UfuqModels

// MARK: - Firestore Access Record

private struct StructureCoordinatorAccessRecord: Codable, Sendable {
    let cohortIDs: [String]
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
        }
    }
}

extension JourneyStageDefinition {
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
            reviewerRole: reviewerRole
        )
    }

    func hasSameContent(as other: JourneyStageDefinition) -> Bool {
        let lhs = normalizedCopy()
        let rhs = other.normalizedCopy()
        return lhs.stage == rhs.stage
            && lhs.instructions == rhs.instructions
            && lhs.requiredEvidence == rhs.requiredEvidence
            && lhs.daysAfterStart == rhs.daysAfterStart
            && lhs.reviewerRole == rhs.reviewerRole
    }

    static var canonicalSevenStages: [JourneyStageDefinition] {
        JourneyStage.allCases.map { stage in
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
    let guidanceChangedStages: [JourneyStage]
    let scheduleChangedStages: [JourneyStage]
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
            return "No published template is active for this cohort yet. Prepare Version \(draftVersion) across the ordered stages below before reviewing and publishing."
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
                guidanceChangedStages: draftStages.map(\.stage),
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
        var guidanceChanged: [JourneyStage] = []
        var scheduleChanged: [JourneyStage] = []

        for (index, draftStage) in draftStages.enumerated() {
            let normalizedDraft = draftStage.normalizedCopy()
            guard let (publishedIndex, rawPublished) = publishedByStage[draftStage.stage] else {
                modified.insert(draftStage.stage)
                guidanceChanged.append(draftStage.stage)
                continue
            }

            let normalizedPublished = rawPublished.normalizedCopy()
            let guidanceDiffers = normalizedDraft.instructions != normalizedPublished.instructions
                || normalizedDraft.requiredEvidence != normalizedPublished.requiredEvidence
                || normalizedDraft.reviewerRole != normalizedPublished.reviewerRole
            let scheduleDiffers = normalizedDraft.daysAfterStart != normalizedPublished.daysAfterStart
            let positionDiffers = index != publishedIndex

            if guidanceDiffers {
                guidanceChanged.append(draftStage.stage)
            }
            if scheduleDiffers {
                scheduleChanged.append(draftStage.stage)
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
            return "updates \(stage.structureTitle) (\(stage.structureStageName.lowercased())) guidance."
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
            return "updates \(stage.structureStageName.lowercased()) guidance"
        }
        var clauses: [String] = []
        if !guidanceChangedStages.isEmpty {
            clauses.append("updates milestone guidance")
        }
        if !scheduleChangedStages.isEmpty {
            clauses.append("updates stage schedule offsets")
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
    var warnings: [String] = []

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

enum CoordinatorStructureError: LocalizedError {
    case missingCohortScope
    case emptyStages
    case emptyStageInstructions(stageTitle: String)
    case noChangesToPublish
    case scopeAcknowledgementRequired
    case draftPersistenceUnavailable
    case publicationBackendUnavailable

    var errorDescription: String? {
        switch self {
        case .missingCohortScope:
            return "No authorized cohort scope was found for your coordinator account."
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

    func fetchSnapshot(uid: String) async throws -> CoordinatorStructureSnapshot {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }

        let grantedCohorts = try await fetchGrantedCohorts(uid: uid)
        var warnings: [String] = []

        // 1. Load authorized projects from both direct coordinatorIDs assignment and granted cohorts.
        var projectsByID: [String: Project] = [:]
        let directProjects = try await projectService.projects(uid: uid, role: .coordinator)
        for project in directProjects {
            projectsByID[project.id] = project
        }

        for cohortID in grantedCohorts {
            do {
                let cohortProjects = try await fetchProjects(forCohort: cohortID)
                for project in cohortProjects {
                    projectsByID[project.id] = project
                }
            } catch {
                warnings.append("Projects in cohort \(cohortID) could not be completely verified.")
            }
        }

        let monitoredProjects = projectsByID.values.filter { $0.status != .cancelled }

        // Resolve authorized cohort IDs in deterministic priority order.
        var authorizedCohorts: [String] = []
        var seenCohorts: Set<String> = []
        for cohortID in grantedCohorts where seenCohorts.insert(cohortID).inserted {
            authorizedCohorts.append(cohortID)
        }
        for project in monitoredProjects.sorted(by: { $0.createdAt > $1.createdAt }) {
            let trimmed = project.cohortID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seenCohorts.insert(trimmed).inserted {
                authorizedCohorts.append(trimmed)
            }
        }

        let primaryCohortID = authorizedCohorts.first

        // 2. Load cohort studentProfiles for programme name derivation where authorized by coordinatorAccess.
        var profiles: [StudentProfile] = []
        if let primaryCohortID, grantedCohorts.contains(primaryCohortID) {
            do {
                profiles = try await fetchStudentProfiles(forCohort: primaryCohortID)
            } catch {
                warnings.append("Programme metadata from cohort student profiles could not be verified.")
            }
        }

        // 3. Load published journeyTemplates strictly within Firestore security rules (`publishedAt is timestamp`).
        var templatesByID: [String: JourneyTemplate] = [:]
        do {
            let publishedTemplates = try await fetchPublishedTemplates()
            for template in publishedTemplates {
                if authorizedCohorts.isEmpty || authorizedCohorts.contains(template.cohortID) {
                    templatesByID[template.id] = template
                }
            }
        } catch {
            warnings.append("Published CLP templates could not be queried from Firestore.")
        }

        // Also resolve any journeyTemplateID explicitly referenced by authorized cohort projects.
        let cohortProjects: [Project]
        if let primaryCohortID {
            cohortProjects = monitoredProjects.filter { $0.cohortID == primaryCohortID }
        } else {
            cohortProjects = Array(monitoredProjects)
        }

        let referencedTemplateIDs = Set(
            cohortProjects
                .map { $0.journeyTemplateID.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )

        for templateID in referencedTemplateIDs where templatesByID[templateID] == nil {
            do {
                if let template = try await fetchPublishedTemplate(id: templateID) {
                    templatesByID[template.id] = template
                }
            } catch {
                warnings.append("Referenced template \(templateID) is unpublished or unavailable.")
            }
        }

        // Select the active (highest version) published template for the primary cohort.
        let matchingTemplates: [JourneyTemplate]
        if let primaryCohortID {
            let cohortMatches = templatesByID.values.filter { $0.cohortID == primaryCohortID }
            matchingTemplates = cohortMatches.isEmpty ? Array(templatesByID.values) : cohortMatches
        } else {
            matchingTemplates = Array(templatesByID.values)
        }

        let activePublishedTemplate = matchingTemplates.sorted { lhs, rhs in
            if lhs.version != rhs.version {
                return lhs.version > rhs.version
            }
            let lhsDate = lhs.publishedAt ?? .distantPast
            let rhsDate = rhs.publishedAt ?? .distantPast
            if lhsDate != rhsDate {
                return lhsDate > rhsDate
            }
            return lhs.id < rhs.id
        }.first

        // 4. Load authorized milestones for active projects in the primary cohort to surface actual stage due dates.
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
        let programmeTitle = Self.makeProgrammeTitle(
            profiles: profiles,
            primaryCohortID: primaryCohortID,
            templateCohortID: activePublishedTemplate?.cohortID
        )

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
            initialDraftStages: seedStages,
            stageDueDates: stageDueDates,
            activeJourneysCount: activeCohortProjects.count,
            lastSavedAt: nil,
            warnings: Array(Set(warnings)).sorted()
        )
    }

    func saveDraft(
        cohortID: String?,
        draftVersion: Int,
        stages: [JourneyStageDefinition]
    ) async throws -> Date {
        try validateStages(cohortID: cohortID, stages: stages)
        guard draftVersion >= 1 else {
            throw CoordinatorStructureError.emptyStages
        }

        // Firestore rules enforce `allow read: if active() && resource.data.publishedAt is timestamp;`
        // and deny all client writes on `/journeyTemplates/{id}`. Never simulate a persisted save.
        throw CoordinatorStructureError.draftPersistenceUnavailable
    }

    func publishDraft(
        cohortID: String?,
        publishedTemplate: JourneyTemplate?,
        draftVersion: Int,
        stages: [JourneyStageDefinition],
        acknowledgedScope: Bool
    ) async throws -> JourneyTemplate {
        try validateStages(cohortID: cohortID, stages: stages)

        guard acknowledgedScope else {
            throw CoordinatorStructureError.scopeAcknowledgementRequired
        }

        let diff = CoordinatorStructureDiff.compute(
            publishedTemplate: publishedTemplate,
            draftStages: stages
        )
        guard diff.hasChanges, draftVersion > (publishedTemplate?.version ?? 0) else {
            throw CoordinatorStructureError.noChangesToPublish
        }

        // Firestore rules deny client writes to `/journeyTemplates/{id}` so published template
        // versions remain server-validated and immutable. Never bypass rules or fake publication.
        throw CoordinatorStructureError.publicationBackendUnavailable
    }

    // MARK: - Validation

    private func validateStages(
        cohortID: String?,
        stages: [JourneyStageDefinition]
    ) throws {
        let trimmedCohort = cohortID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedCohort.isEmpty else {
            throw CoordinatorStructureError.missingCohortScope
        }
        guard !stages.isEmpty else {
            throw CoordinatorStructureError.emptyStages
        }
        for stageDef in stages {
            let trimmedInstructions = stageDef.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedInstructions.isEmpty else {
                throw CoordinatorStructureError.emptyStageInstructions(stageTitle: stageDef.stage.structureTitle)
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

    private func fetchProjects(forCohort cohortID: String) async throws -> [Project] {
        let result = try await Firestore.firestore()
            .collection("projects")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)

        return try result.documents.map { document in
            let project = try document.data(as: Project.self)
            guard project.id == document.documentID,
                  project.cohortID == cohortID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return project
        }
    }

    private func fetchStudentProfiles(forCohort cohortID: String) async throws -> [StudentProfile] {
        let result = try await Firestore.firestore()
            .collection("studentProfiles")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)

        return try result.documents.map { document in
            let profile = try document.data(as: StudentProfile.self)
            guard profile.id == document.documentID,
                  profile.cohortID == cohortID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return profile
        }
    }

    /// Single-field timestamp query satisfies `resource.data.publishedAt is timestamp` without requiring a composite index.
    private func fetchPublishedTemplates() async throws -> [JourneyTemplate] {
        let epoch = Timestamp(seconds: 0, nanoseconds: 0)
        let result = try await Firestore.firestore()
            .collection("journeyTemplates")
            .whereField("publishedAt", isGreaterThan: epoch)
            .getDocuments(source: .server)

        return try result.documents.map { document in
            let template = try document.data(as: JourneyTemplate.self)
            guard template.id == document.documentID,
                  template.publishedAt != nil else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return template
        }
    }

    private func fetchPublishedTemplate(id: String) async throws -> JourneyTemplate? {
        let snapshot = try await Firestore.firestore()
            .collection("journeyTemplates")
            .document(id)
            .getDocument(source: .server)

        guard snapshot.exists else { return nil }
        let template = try snapshot.data(as: JourneyTemplate.self)
        guard template.id == snapshot.documentID,
              template.publishedAt != nil else {
            throw FirebaseProjectService.ReadError.invalidRecord
        }
        return template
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
            warnings: []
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
            warnings: []
        )
    }
}
#endif
