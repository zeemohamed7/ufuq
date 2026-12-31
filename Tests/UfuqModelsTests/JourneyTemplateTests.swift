import Foundation
import Testing
import UfuqModels

@Test func dateOnlyEditChangesStageSchedule() {
    let initial = JourneyStageDefinition(stage: .launch, instructions: "Proposal", requiredEvidence: [],
                                         daysAfterStart: 0, reviewerRole: .supervisor)
    var draft = initial
    draft.dueDate = Date(timeIntervalSince1970: 1700000000)
    #expect(!initial.hasSameSchedule(as: draft))
    let saved = draft
    draft.dueDate = saved.dueDate?.addingTimeInterval(86400)
    #expect(!saved.hasSameSchedule(as: draft))
    #expect(saved.hasSameSchedule(as: saved))
}

@Test func publishedVersionsNeverLeakBetweenCohorts() {
    func template(_ cohort: String, _ version: Int, published: Bool = true) -> JourneyTemplate {
        JourneyTemplate(id: "\(cohort)_v\(version)", cohortID: cohort, version: version,
                        stages: [], publishedAt: published ? Date() : nil)
    }
    let records = [template("a", 2), template("b", 9), template("a", 1), template("a", 3, published: false)]
    #expect(JourneyTemplate.latestPublished(in: "a", among: records)?.version == 2)
    #expect(JourneyTemplate.latestPublished(in: "c", among: records) == nil)
}

@Test func restoreOnlyCurrentCohortAndNextDraftVersion() {
    let published = JourneyTemplate(id: "a_v1", cohortID: "a", version: 1, stages: [], publishedAt: Date())
    #expect(JourneyTemplate.canRestoreDraft(cohortID: "a", version: 2, selected: "a", published: published))
    #expect(!JourneyTemplate.canRestoreDraft(cohortID: "a", version: 1, selected: "a", published: published))
    #expect(!JourneyTemplate.canRestoreDraft(cohortID: "a", version: 2, selected: "b", published: published))
    #expect(JourneyTemplate.canRestoreDraft(cohortID: "b", version: 1, selected: "b", published: nil))
}

@Test func clpStructureNotificationDestinationAndSummariesRoundTrip() throws {
    let encoded = try JSONEncoder().encode(NotificationDestination.clpStructure)
    let decodedDestination = try JSONDecoder().decode(NotificationDestination.self, from: encoded)
    #expect(decodedDestination == .clpStructure)

    let template = JourneyTemplate(
        id: "cohort_v2",
        cohortID: "cohort",
        version: 2,
        stages: [],
        publishedAt: Date(timeIntervalSince1970: 1700000000),
        changeSummary: "Semester 1 (v2): Updated guidance for Project proposal.",
        studentChangeSummary: "Upcoming CLP structure (v2): Updated guidance for Project proposal."
    )
    let templateData = try JSONEncoder().encode(template)
    let decodedTemplate = try JSONDecoder().decode(JourneyTemplate.self, from: templateData)
    #expect(decodedTemplate.changeSummary == template.changeSummary)
    #expect(decodedTemplate.studentChangeSummary == template.studentChangeSummary)
}

@Test func submissionRequirementsSurviveTemplateRoundTrip() throws {
    let requirements = [StageSubmissionRequirement(title: "Reflection", type: .text),
                        StageSubmissionRequirement(title: "Supporting document", type: .pdf)]
    let stage = JourneyStageDefinition(stage: .orbit, instructions: "Reflect", requiredEvidence: requirements.map(\.title),
                                       daysAfterStart: 14, reviewerRole: .supervisor, submissionRequirements: requirements)
    let decoded = try JSONDecoder().decode(JourneyStageDefinition.self, from: JSONEncoder().encode(stage))
    #expect(decoded.resolvedSubmissionRequirements == requirements)
    #expect(decoded.requiredEvidence == ["Reflection", "Supporting document"])
    var changed = decoded
    changed.submissionRequirements?[0].type = .pdf
    #expect(changed != decoded)
}

@Test func legacyStageDefinitionsKeepEvidenceAndDecodeWithoutTypes() throws {
    for (stage, expectedType) in [(JourneyStage.launch, StageSubmissionType.pdf), (.orbit, .text)] {
        let legacy = JourneyStageDefinition(stage: stage, instructions: "Instructions", requiredEvidence: ["Evidence"],
                                            daysAfterStart: 0, reviewerRole: .supervisor)
        let decoded = try JSONDecoder().decode(JourneyStageDefinition.self, from: JSONEncoder().encode(legacy))
        #expect(decoded.submissionRequirements == nil)
        #expect(decoded.resolvedSubmissionRequirements == [StageSubmissionRequirement(title: "Evidence", type: expectedType)])
    }
}

@Test func stageDeadlineUsesSemesterCalendarDay() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 10800)!
    let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: 1700000000))
    let start = midnight.addingTimeInterval(36000)
    func early(_ date: Date?) -> Bool {
        JourneyStageDefinition.isDueBeforeSemester(date, start: start, calendar: calendar)
    }
    #expect(early(midnight.addingTimeInterval(-1)))
    #expect(!early(midnight))
    #expect(!early(midnight.addingTimeInterval(86400)))
    #expect(!early(nil))
    #expect(!JourneyStageDefinition.isDueBeforeSemester(midnight, start: nil))
}

@Test func draftDeadlinesMustIncreaseAcrossUndatedStages() {
    let calendar = Calendar.current
    let day = calendar.startOfDay(for: Date(timeIntervalSince1970: 1700000000))
    let first = JourneyStageDefinition(stage: .launch, instructions: "", requiredEvidence: [],
                                       daysAfterStart: 0, reviewerRole: .supervisor, dueDate: day)
    var middle = first
    middle.stage = .orbit
    middle.dueDate = nil
    var last = first
    last.stage = .landing
    last.dueDate = day.addingTimeInterval(3600)
    #expect(JourneyStageDefinition.firstDeadlineConflict(in: [first, middle, last])?.later.stage == .landing)
    last.dueDate = calendar.date(byAdding: .day, value: 1, to: day)
    #expect(JourneyStageDefinition.firstDeadlineConflict(in: [first, middle, last]) == nil)
    #expect(JourneyStageDefinition.firstDeadlineConflict(in: [last, first])?.later.stage == .launch)
}
