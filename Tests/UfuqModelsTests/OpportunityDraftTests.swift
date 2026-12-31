import Foundation
import Testing
import UfuqModels

@Test func opportunityAutosaveIgnoresDefaultsAndBlankInput() {
    var defaults = OpportunityDraft()
    defaults.capacityText = "1"
    defaults.organizationName = "Example Studio"
    var draft = defaults
    #expect(!draft.hasInput(comparedTo: defaults))
    draft.title = "  \n"
    draft.description = " "
    #expect(!draft.hasInput(comparedTo: defaults))
    draft.location = "Manama"
    #expect(draft.hasInput(comparedTo: defaults))
    draft.location = ""
    #expect(!draft.hasInput(comparedTo: defaults))
    draft.arrangement = .remote
    #expect(draft.hasInput(comparedTo: defaults))
    draft = defaults
    draft.organizationName = "Another Studio"
    #expect(draft.hasInput(comparedTo: defaults))
}

@Test func incompleteOpportunityDraftCanBeSaved() {
    #expect(OpportunityDraft().validationMessage == nil)
}
@Test func draftRejectsInvalidCapacityAndOversizedContent() {
    for value in ["0", "-1", "1.5", "abc"] {
        var draft = OpportunityDraft(); draft.capacityText = value
        #expect(draft.validationMessage != nil)
    }
    var draft = OpportunityDraft(); draft.capacityText = " 3 "
    #expect(draft.validationMessage == nil)
    draft.title = String(repeating: "a", count: 201)
    #expect(draft.validationMessage != nil)
}

@Test func opportunityDatesValidateStrictOrderingAndProgress() {
    var draft = OpportunityDraft()
    let start = Date(timeIntervalSince1970: 2_000_000_000)
    draft.startDate = start
    draft.endDate = start
    draft.applicationDeadline = start
    #expect(draft.endDateError != nil)
    #expect(draft.deadlineError != nil)
    #expect(draft.durationWeeks() == nil)
    draft.endDate = start.addingTimeInterval(86400 * 14)
    draft.applicationDeadline = start.addingTimeInterval(-86400)
    #expect(draft.endDateError == nil)
    #expect(draft.deadlineError == nil)
    #expect(draft.durationWeeks() == 2)
    #expect(draft.sectionCompletion(now: start.addingTimeInterval(-86400 * 2)) == [false, false, false])
    draft.title = "Placement"; draft.organizationName = "Organization"; draft.description = "Summary"
    draft.location = "Location"; draft.capacityText = "1"; draft.eligibility = "Requirements"
    #expect(draft.sectionCompletion(now: start.addingTimeInterval(-86400 * 2)) == [true, true, true])
    #expect(draft.sectionCompletion(now: start)[1] == false)
    draft.title = String(repeating: "x", count: 201)
    #expect(draft.sectionCompletion()[0] == false)
}

@Test func opportunityDurationUsesCalendarDaysAcrossYearAndDaylightSaving() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    var draft = OpportunityDraft()
    draft.startDate = calendar.date(from: DateComponents(year: 2026, month: 11, day: 2))
    draft.endDate = calendar.date(from: DateComponents(year: 2027, month: 1, day: 25))
    #expect(draft.durationWeeks(calendar: calendar) == 12)
    draft.startDate = calendar.date(from: DateComponents(year: 2026, month: 3, day: 7))
    draft.endDate = calendar.date(from: DateComponents(year: 2026, month: 3, day: 14))
    #expect(draft.durationWeeks(calendar: calendar) == 1)
}

@Test func coverPolicyRejectsUntrustedURLsAndPrivateAssets() {
    let image = CloudinaryImage(publicID: "opportunity-covers/photo", secureURL: URL(string: "https://res.cloudinary.com/hkzrvbvf/image/upload/v1/opportunity-covers/photo.jpg")!, version: 1, width: 1600, height: 900)
    #expect(OpportunityCoverPolicy.isValid(image))
    var draft = OpportunityDraft()
    draft.coverImage = image
    #expect(draft.validationMessage == nil)
    draft.coverImage?.secureURL = URL(string: "https://example.com/photo.jpg")!
    #expect(draft.validationMessage != nil)
    draft.coverImage = image
    draft.coverImage?.publicID = "cvs/private"
    #expect(draft.validationMessage != nil)
    draft.coverImage = image
    draft.coverImage?.height = 1601
    #expect(draft.validationMessage != nil)
    draft.coverImage = nil
    #expect(draft.validationMessage == nil)
}
