import Foundation
import Testing
@testable import UfuqModels

struct ProfileLinkTests {
    @Test func acceptsFullHTTPSLinks() {
        #expect(ProfileLink.normalized("https://github.com/sara", kind: .github) == "https://github.com/sara")
        #expect(ProfileLink.normalized("https://www.linkedin.com/in/sara", kind: .linkedIn) == "https://www.linkedin.com/in/sara")
    }

    @Test func addsHTTPSWhenTheSchemeIsMissing() {
        #expect(ProfileLink.normalized("github.com/sara", kind: .github) == "https://github.com/sara")
    }

    @Test func rejectsInsecureOrWrongSiteLinks() {
        #expect(ProfileLink.normalized("http://github.com/sara", kind: .github) == nil)
        #expect(ProfileLink.normalized("https://github.com.evil.com/sara", kind: .github) == nil)
        #expect(ProfileLink.normalized("https://linkedin.com/in/sara", kind: .github) == nil)
    }

    @Test func rejectsEmptyProfilePathsAndBadText() {
        #expect(ProfileLink.normalized("https://github.com/", kind: .github) == nil)
        #expect(ProfileLink.normalized("", kind: .github) == nil)
        #expect(ProfileLink.normalized("github.com/sara smith", kind: .github) == nil)
    }

    @Test func rejectsVeryLongLinks() {
        let long = "https://github.com/" + String(repeating: "a", count: 200)
        #expect(ProfileLink.normalized(long, kind: .github) == nil)
    }
}
