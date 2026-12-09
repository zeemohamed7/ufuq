import Foundation
import Testing
import UfuqModels

@Test func supervisorNamesAreOptionalForExistingProjectRecords() throws {
    let record = #"{"id":"p","opportunityID":"o","title":"Project","studentIDs":["s"],"supervisorIDs":["t"],"industryPartnerIDs":[],"coordinatorIDs":[],"cohortID":"c","journeyTemplateID":"j","status":"active","createdAt":0}"#
    var project = try JSONDecoder().decode(Project.self, from: Data(record.utf8))
    #expect(project.supervisorNames == nil)
    #expect(project.supervisorDisplayName(for: "t") == nil)
    project.supervisorNames = ["t": "  Test Supervisor  ", "removed": "Former Supervisor"]
    #expect(project.supervisorDisplayName(for: "t") == "Test Supervisor")
    #expect(project.supervisorDisplayName(for: "removed") == nil)
    let decoded = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
    #expect(decoded.supervisorDisplayName(for: "t") == "Test Supervisor")
    project.supervisorNames = ["t": " \n "]
    #expect(project.supervisorDisplayName(for: "t") == nil)
}
