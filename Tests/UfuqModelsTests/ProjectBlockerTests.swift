import Testing
import UfuqModels

@Test func blockerDescriptionIsTrimmedBoundedAndPreservesLineBreaks() {
    #expect(ProjectBlocker.validatedText(" \n\t ") == nil)
    #expect(ProjectBlocker.validatedText("  Login failed\nNeed access. \n") == "Login failed\nNeed access.")
    let full = String(repeating: "a", count: ProjectBlocker.limit)
    #expect(ProjectBlocker.validatedText(full + " ") == full)
    #expect(ProjectBlocker.validatedText(full + "b") == nil)
}
