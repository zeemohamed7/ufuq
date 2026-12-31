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

@Test func accountEmailAcceptsExternalPartnersAndRejectsMalformedInput() {
    #expect(EmailRecipient.isValidAccountAddress("  name+work@example.com  "))
    #expect(EmailRecipient.isValidAccountAddress("user@ufuq.test"))
    var draft = PartnerRegistrationDraft()
    draft.contactName = "Contact"
    draft.organizationName = "Studio"
    draft.organizationDescription = "Placements"
    draft.jobTitle = "Manager"
    for value in ["no-at-sign", "a@@example.org", "a b@example.org", "a@.org", "a@example", "a@host..org"] {
        draft.email = value
        #expect(draft.validationMessage == "Enter a valid work email address.")
    }
}
