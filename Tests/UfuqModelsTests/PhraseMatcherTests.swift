import Testing
@testable import UfuqModels

@Test func wholeWordsOnly() {
    #expect(!PhraseMatcher.contains("copy", in: "Used microscopy to identify species"))
    #expect(!PhraseMatcher.contains("REST", in: "Designed a restaurant discovery app"))
    #expect(!PhraseMatcher.contains("Swift", in: "Built a SwiftUI app"))
}

@Test func matchesWholePhrasesIgnoringCase() {
    #expect(PhraseMatcher.contains("REST", in: "Built REST APIs with Express"))
    #expect(PhraseMatcher.contains("unit tests", in: "Wrote Unit Tests with XCTest"))
    #expect(PhraseMatcher.contains("SwiftUI", in: "Built apps in Swift and SwiftUI."))
}

@Test func keepsTechnologyPunctuation() {
    #expect(PhraseMatcher.contains("C++", in: "Skills: Java, C++, Python"))
    #expect(PhraseMatcher.contains("Node.js", in: "Backend in Node.js and MongoDB"))
}

@Test func emptyPhraseNeverMatches() {
    #expect(!PhraseMatcher.contains("", in: "anything"))
}
