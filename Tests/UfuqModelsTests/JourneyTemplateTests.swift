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
