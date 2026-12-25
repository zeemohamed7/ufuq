import Foundation
import Testing
import UfuqModels

@Test func emailLinksPreserveOneRecipient() throws {
    let recipient = try #require(EmailRecipient("  dana+clp@example.test  "))
    #expect(recipient.address == "dana+clp@example.test")
    #expect(recipient.composeURL(for: .system)?.absoluteString == "mailto:dana%2Bclp@example.test")
    #expect(recipient.composeURL(for: .gmail)?.absoluteString == "googlegmail:///co?to=dana%2Bclp@example.test")
    #expect(recipient.composeURL(for: .outlook)?.absoluteString == "ms-outlook://compose?to=dana%2Bclp@example.test")
}

@Test func emailLinksRejectExtraRecipientsAndEscapeHeaders() throws {
    for invalid in ["", "a@", "no-address", "a@b,c@d", "a@b;c@d", "a@b\r\nBcc:test"] {
        #expect(EmailRecipient(invalid) == nil)
    }
    let recipient = try #require(EmailRecipient("a?x=1&cc=b@example.test"))
    for client in EmailRecipient.Client.allCases {
        let url = try #require(recipient.composeURL(for: client))
        #expect(!url.absoluteString.contains("&cc="))
        #expect(!url.absoluteString.contains("?x="))
    }
}
