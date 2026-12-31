import XCTest
import UfuqModels

final class CoordinatorAccessTests: XCTestCase {
    func testExplicitProgrammeOverridesLegacyGrants() throws {
        let access = CoordinatorAccess(id: "c", cohortIDs: ["ict", "business"],
                                       programmeIDs: ["business", "engineering"], programmeID: "computing")
        XCTAssertEqual(access.assignedProgrammeID, "computing")
        let decoded = try JSONDecoder().decode(CoordinatorAccess.self, from: JSONEncoder().encode(access))
        XCTAssertEqual(decoded.assignedProgrammeID, "computing")
    }

    func testLegacyMultipleProgrammeGrantsResolveOnlyFirst() throws {
        let data = Data(#"{"id":"c","cohortIDs":["one","two"],"programmeIDs":["ict","business"]}"#.utf8)
        let access = try JSONDecoder().decode(CoordinatorAccess.self, from: data)
        XCTAssertEqual(access.assignedProgrammeID, "ict")
        XCTAssertNil(CoordinatorAccess(id: "legacy", cohortIDs: ["one"]).assignedProgrammeID)
    }
}
