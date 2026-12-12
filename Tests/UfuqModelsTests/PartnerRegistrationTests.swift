import Foundation
import Testing
import UfuqModels

@Test func partnerSignupRequiresContactAndOrganisationDetails() {
    var draft = PartnerRegistrationDraft()
    #expect(draft.validationMessage != nil)
    draft.contactName = "Contact"; draft.email = "contact@example.test"
    draft.organizationName = "Organisation"; draft.jobTitle = "Manager"
    draft.organizationDescription = "Design placements"
    #expect(draft.validationMessage == nil)
    draft.phone = String(repeating: "1", count: 41)
    #expect(draft.validationMessage != nil)
    draft.phone = ""
    for website in ["https://example.test", ""] {
        draft.website = website; #expect(draft.validationMessage == nil)
    }
    for website in ["http://example.test", "javascript:alert(1)", "https://user:secret@example.test", "https://"] {
        draft.website = website; #expect(draft.validationMessage != nil)
    }
    draft.website = ""; draft.contactName = "  \n "
    #expect(draft.validationMessage != nil)
}
