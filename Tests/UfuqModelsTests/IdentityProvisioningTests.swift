import Foundation
import XCTest
@testable import UfuqModels

final class IdentityProvisioningTests: XCTestCase {
    func testActiveDirectoryAccountsRespectCohortAccessAndDeduplicatePeople() {
        func entry(_ id: String, _ cohort: String, _ status: AccountStatus = .active) -> AcademicDirectoryEntry {
            AcademicDirectoryEntry(id: id, cohortID: cohort, role: .student, email: "\(id)@example.test",
                                   displayName: id, accountStatus: status, programmeID: "p", updatedAt: .distantPast)
        }
        let entries = [
            entry("alice", "b"), entry("alice", "a"), entry("bob", "a", .suspended),
            entry("carol", "a"), entry("dana", "a"), entry("dana", "b")
        ]
        let active = AcademicDirectoryEntry.activeUniqueAccounts(
            entries, activeIDsByCohort: ["a": ["alice", "bob"], "b": ["alice", "dana"]]
        )
        XCTAssertEqual(active.map(\.id), ["alice", "dana"])
        XCTAssertEqual(active.map(\.cohortID), ["a", "b"])
    }

    func testDirectoryGroupingRetainsCohortAccessAndMatchesActiveKpi() throws {
        func entry(_ id: String, _ cohort: String, _ status: AccountStatus = .active) -> AcademicDirectoryEntry {
            AcademicDirectoryEntry(id: id, cohortID: cohort, role: .supervisor, email: "\(id)@example.test",
                                   displayName: id, accountStatus: status, programmeID: "p", updatedAt: .distantPast)
        }
        let entries = [entry("alice", "a"), entry("alice", "b"), entry("bob", "a"),
                       entry("carol", "b", .suspended), entry("dana", "a")]
        let activeIDs: [String: Set<String>] = ["a": ["carol", "dana"], "b": ["alice", "carol"]]
        let accounts = AcademicDirectoryAccount.grouped(entries, activeIDsByCohort: activeIDs)
        XCTAssertEqual(accounts.map(\.id), ["alice", "bob", "carol", "dana"])
        XCTAssertEqual(accounts.filter(\.isActive).map(\.id), ["alice", "dana"])
        XCTAssertEqual(accounts.filter { !$0.isActive }.map(\.id), ["bob", "carol"])
        let alice = try XCTUnwrap(accounts.first { $0.id == "alice" })
        XCTAssertEqual(alice.entry.cohortID, "b")
        XCTAssertEqual(alice.cohortEntries.map(\.cohortID), ["a", "b"])
        XCTAssertEqual(AcademicDirectoryEntry.activeUniqueAccounts(entries, activeIDsByCohort: activeIDs).map(\.id),
                       accounts.filter(\.isActive).map(\.id))
    }

    func testDirectoryNeverUsesFirebaseUIDAsStudentNumber() throws {
        let json = Data(#"{"id":"firebase-id","cohortID":"cohort","role":"student","email":"student@example.test","displayName":"Student","accountStatus":"active","programmeID":"p","updatedAt":0}"#.utf8)
        var entry = try JSONDecoder().decode(AcademicDirectoryEntry.self, from: json)
        XCTAssertNil(entry.universityStudentNumber)
        entry.studentNumber = " firebase-id "
        XCTAssertNil(entry.universityStudentNumber)
        entry.studentNumber = " 001234 "
        XCTAssertEqual(entry.universityStudentNumber, "001234")
    }

    func testMissingDisplayNameFallsBackToEmailWithoutChangingSavedName() throws {
        let missingName = Data(#"{"id":"student-1","email":"student@example.test","roles":["student"],"status":"active","createdAt":0,"updatedAt":0}"#.utf8)
        let account = try JSONDecoder().decode(UserAccount.self, from: missingName)
        XCTAssertEqual(account.displayName, "student@example.test")

        let savedName = Data(#"{"id":"student-2","email":"student@example.test","displayName":"  Student Name  ","roles":["student"],"status":"active","createdAt":0,"updatedAt":0}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(UserAccount.self, from: savedName).displayName, "Student Name")
    }

    func testStudentProfileCanDecodeWithoutStudentNumberOrProgrammeID() throws {
        let data = Data(#"{"id":"student-1","programme":"Demo programme","cohortID":"cohort-1","contactEmail":"student@example.test","introduction":"","interests":[],"skills":[],"developmentGoal":null,"cv":null,"recommendationConsent":false,"updatedAt":0}"#.utf8)
        let profile = try JSONDecoder().decode(StudentProfile.self, from: data)
        XCTAssertNil(profile.studentNumber)
        XCTAssertNil(profile.programmeID)
        XCTAssertEqual(profile.cohortID, "cohort-1")
    }

    func testUniversityRegistryEntryUsesEmailKeyedRecordWithoutCohortEligibility() throws {
        let data = Data(#"{"id":"firebase-uid","normalizedEmail":"student@example.test","permittedRole":"student","isEnabled":true,"displayName":"Student"}"#.utf8)
        let entry = try JSONDecoder().decode(UniversityAccountRegistryEntry.self, from: data)
        XCTAssertEqual(entry.id, "firebase-uid")
        XCTAssertEqual(entry.normalizedEmail, "student@example.test")
        XCTAssertEqual(entry.permittedRole, .student)
        XCTAssertTrue(entry.isEnabled)
        XCTAssertEqual(entry.displayName, "Student")
    }

    func testProvisioningModelsOmitUncollectedIdentityFields() throws {
        let account = UserAccount(id: "student-1", email: "student@example.test",
                                  roles: [.student], status: .active, avatar: nil,
                                  createdAt: Date(), updatedAt: Date())
        XCTAssertEqual(account.displayName, account.email)

        let profile = StudentProfile(id: account.id, programme: "Demo programme",
                                     cohortID: "cohort-1", contactEmail: account.email,
                                     introduction: "", interests: [], skills: [],
                                     developmentGoal: nil, cv: nil,
                                     recommendationConsent: false, updatedAt: Date())
        XCTAssertNil(profile.studentNumber)
        let encoded = try JSONEncoder().encode(profile)
        let record = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(record["studentNumber"])
    }
}
