import Testing
import UfuqModels

@Test func cvPreparationRequiresEveryCheckAndAnUploadedCV() {
    let all = Set(CVPreparationStep.allCases)
    #expect(CVPreparationStep.isComplete(all, hasCV: true))
    #expect(!CVPreparationStep.isComplete(all, hasCV: false))
    #expect(!CVPreparationStep.isComplete([], hasCV: true))
    for step in CVPreparationStep.allCases {
        #expect(!CVPreparationStep.isComplete(all.subtracting([step]), hasCV: true))
    }
}
