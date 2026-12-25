import XCTest
import UfuqModels

final class AcademicSupervisorTests: XCTestCase {
    func testBalancesAndPreservesExistingAssignments() {
        var pool = AcademicSupervisorPool(eligible: ["b", "a"], existing: ["one": "a", "two": "revoked"])
        XCTAssertEqual(pool.assign(studentID: "two"), "b")
        XCTAssertEqual(pool.assign(studentID: "three"), "a")
        XCTAssertEqual(pool.assign(studentID: "one"), "a")
        XCTAssertEqual(pool.assign(studentID: "four"), "b")
    }

    func testPendingWithoutEligibleSupervisor() {
        var pool = AcademicSupervisorPool(eligible: [], existing: [:])
        XCTAssertNil(pool.assign(studentID: "one"))
        var same = AcademicSupervisorPool(eligible: ["one"], existing: [:])
        XCTAssertNil(same.assign(studentID: "one"))
    }
}
