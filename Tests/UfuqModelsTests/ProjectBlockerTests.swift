import Foundation
import Testing
import UfuqModels

@Test func blockerDescriptionIsTrimmedBoundedAndPreservesLineBreaks() {
    #expect(ProjectBlocker.validatedText(" \n\t ") == nil)
    #expect(ProjectBlocker.validatedText("  Login failed\nNeed access. \n") == "Login failed\nNeed access.")
    let full = String(repeating: "a", count: ProjectBlocker.limit)
    #expect(ProjectBlocker.validatedText(full + " ") == full)
    #expect(ProjectBlocker.validatedText(full + "b") == nil)
}

@Test func blockerClassificationAndPriorityPreserveLegacyReports() throws {
    func decode(_ id: String, status: String = "open", urgency: String? = nil,
                category: String? = nil, date: Int) throws -> ProjectBlocker {
        var values: [String: Any] = [
            "id": id, "studentID": "student", "text": "Help",
            "createdAt": date, "status": status
        ]
        if let urgency { values["urgency"] = urgency }
        if let category { values["category"] = category }
        return try JSONDecoder().decode(ProjectBlocker.self, from: JSONSerialization.data(withJSONObject: values))
    }

    let legacy = try decode("legacy", date: 9)
    #expect(legacy.category == nil && legacy.urgency == nil)
    #expect(!legacy.isEscalated)
    let high = try decode("high", urgency: "high", category: "technicalIssue", date: 1)
    #expect(high.category == .technicalIssue && high.urgency == .high)
    let escalated = try decodeEscalated()
    #expect(escalated.isEscalated)
    let reports = try [
        decode("resolved", status: "resolved", urgency: "high", date: 10),
        legacy,
        decode("low", urgency: "low", date: 8),
        decode("medium", urgency: "medium", date: 7),
        high,
        decode("newerHigh", urgency: "high", date: 3)
    ]
    #expect(reports.sorted { ProjectBlocker.prioritizes($0, over: $1) }.map(\.id) ==
            ["newerHigh", "high", "medium", "low", "legacy", "resolved"])
    #expect(throws: (any Error).self) {
        try decode("invalid", urgency: "urgent", date: 1)
    }

    func decodeEscalated() throws -> ProjectBlocker {
        let values: [String: Any] = [
            "id": "escalated", "studentID": "student", "text": "Help",
            "createdAt": 1, "status": "open", "escalated": true,
            "escalatedAt": 2, "escalatedBy": "student"
        ]
        return try JSONDecoder().decode(ProjectBlocker.self, from: JSONSerialization.data(withJSONObject: values))
    }
}
