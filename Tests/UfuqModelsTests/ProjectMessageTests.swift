import Testing
import UfuqModels

@Test func projectMessageTextValidationPreservesMultilineContent() {
    #expect(ProjectMessage.validatedText("  First line\nSecond line  ") == "First line\nSecond line")
    #expect(ProjectMessage.validatedText(String(repeating: "m", count: ProjectMessage.maximumLength))?.count == 2_000)
}

@Test func projectMessageTextValidationRejectsEmptyWhitespaceAndOverlongContent() {
    #expect(ProjectMessage.validatedText("") == nil)
    #expect(ProjectMessage.validatedText(" \n\t ") == nil)
    #expect(ProjectMessage.validatedText(String(repeating: "m", count: ProjectMessage.maximumLength + 1)) == nil)
}
