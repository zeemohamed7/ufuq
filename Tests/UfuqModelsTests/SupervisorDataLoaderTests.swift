import Foundation
import Testing
import UfuqModels

private enum ReadFailure: Error { case denied, malformed }
private func project(_ id: String) -> Project {
    Project(id: id, opportunityID: "o", title: id, studentIDs: ["s"], supervisorIDs: ["t"],
            industryPartnerIDs: [], coordinatorIDs: [], cohortID: "c", journeyTemplateID: "j",
            status: .active, createdAt: Date(), completedAt: nil)
}
private func milestone(_ project: String) -> Milestone {
    Milestone(id: "\(project)-m", projectID: project, studentID: "s", stage: .launch,
              instructions: "", requiredEvidence: [], dueAt: nil, moodleURL: nil,
              reviewerID: "t", status: .inProgress, exemptionReason: nil, approvedAt: nil)
}

@Test @MainActor func assignmentsPublishBeforeAncillaryReadsAndSurviveFailures() async throws {
    var updates: [SupervisorDataSnapshot] = []
    let result = try await SupervisorDataLoader.load(projects: [project("p"), project("q")], names: { p in
        #expect(!updates.isEmpty)
        #expect(updates[0].projects.count == 2)
        return ["s": "Student Name", "unassigned": "Must not display"]
    }, milestones: { p in
        if p.id == "p" { throw ReadFailure.malformed }
        return [milestone(p.id)]
    }, submissions: { _ in throw ReadFailure.denied }, publish: { updates.append($0) })
    #expect(result.projects.count == 2)
    #expect(result.names["p#s"] == "Student Name")
    #expect(result.names["p#unassigned"] == nil)
    #expect(result.milestones.map(\.projectID) == ["q"])
    #expect(result.unavailableProjectIDs == ["p"])
    #expect(result.warnings.count == 3)
    #expect(result.loadingProjectIDs.isEmpty && result.loadingSubmissionProjectIDs.isEmpty)
    #expect(updates.contains { $0.names["p#s"] != nil && $0.loadingProjectIDs.contains("p") })
}

@Test @MainActor func missingNamesDoNotRemoveAssignmentsOrProgress() async throws {
    let result = try await SupervisorDataLoader.load(projects: [project("p")],
        names: { _ in throw ReadFailure.denied }, milestones: { p in [milestone(p.id)] },
        submissions: { _ in [] }, publish: { _ in })
    #expect(result.projects[0].studentIDs == ["s"])
    #expect(result.milestones.count == 1)
    #expect(result.unavailableProjectIDs.isEmpty)
    #expect(result.warnings.count == 1)
}

@Test @MainActor func successfulEmptyProgressDoesNotBecomeAReadError() async throws {
    let result = try await SupervisorDataLoader.load(projects: [project("p")],
        names: { _ in ["s": " Student "] }, milestones: { _ in [] },
        submissions: { _ in [] }, publish: { _ in })
    #expect(result.names["p#s"] == "Student")
    #expect(result.projects.count == 1)
    #expect(result.warnings.isEmpty && result.unavailableProjectIDs.isEmpty)
}

@Test @MainActor func supervisorBlockersCombineAssignedProjectsWithoutDuplicates() async throws {
    func report(_ id: String, _ status: String, _ urgency: String, _ date: Int) throws -> ProjectBlocker {
        let fields: [String: Any] = ["id": id, "studentID": "s", "text": "Help",
                                     "createdAt": date, "status": status, "urgency": urgency]
        return try JSONDecoder().decode(ProjectBlocker.self, from: JSONSerialization.data(withJSONObject: fields))
    }
    let high = try report("high", "open", "high", 1)
    let low = try report("low", "open", "low", 2)
    let resolved = try report("resolved", "resolved", "high", 3)
    var calls: [String] = []
    let items = try await SupervisorBlockerLoader.load(projects: [project("p"), project("q"), project("p")]) { project in
        calls.append(project.id)
        return project.id == "p" ? [low, resolved] : [high]
    }
    #expect(calls == ["p", "q"])
    #expect(items.map(\.report.id) == ["high", "low", "resolved"])
    #expect(items.map(\.project.id) == ["q", "p", "p"])
}

@Test @MainActor func supervisorBlockersDoNotReturnPartialResultsAfterFailure() async {
    await #expect(throws: ReadFailure.self) {
        try await SupervisorBlockerLoader.load(projects: [project("p"), project("q")]) { project in
            if project.id == "q" { throw ReadFailure.denied }
            return []
        }
    }
}
