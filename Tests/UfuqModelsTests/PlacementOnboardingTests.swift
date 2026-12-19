import Foundation
import Testing
@testable import UfuqModels

@Suite struct PlacementOnboardingTests {
    private func project(
        _ id: String,
        createdAt: Date,
        students: [String] = ["student"],
        status: ProjectStatus = .active
    ) -> Project {
        Project(
            id: id,
            opportunityID: "opportunity",
            title: id,
            studentIDs: students,
            supervisorIDs: [],
            industryPartnerIDs: [],
            coordinatorIDs: [],
            cohortID: "cohort",
            journeyTemplateID: "journey",
            status: status,
            createdAt: createdAt,
            completedAt: nil
        )
    }

    @Test func firstLaunchSelectsNewestActiveAssignedProject() {
        let older = project("older", createdAt: Date(timeIntervalSince1970: 1))
        let newest = project("newest", createdAt: Date(timeIntervalSince1970: 2))
        let cancelled = project("cancelled", createdAt: Date(timeIntervalSince1970: 3), status: .cancelled)
        let completed = project("completed", createdAt: Date(timeIntervalSince1970: 4), status: .completed)
        let otherStudent = project("other", createdAt: Date(timeIntervalSince1970: 5), students: ["someone-else"])

        let selected = PlacementOnboarding.nextUnacknowledgedProject(
            from: [older, newest, cancelled, completed, otherStudent],
            studentID: "student",
            acknowledgedProjectIDs: []
        )

        #expect(selected?.id == "newest")
    }

    @Test func acknowledgedProjectIsSkippedAndNewAssignmentGetsItsOwnOnboarding() {
        let existing = project("existing", createdAt: Date(timeIntervalSince1970: 1))
        let newlyAssigned = project("new", createdAt: Date(timeIntervalSince1970: 2))

        let selected = PlacementOnboarding.nextUnacknowledgedProject(
            from: [existing, newlyAssigned],
            studentID: "student",
            acknowledgedProjectIDs: ["existing"]
        )

        #expect(selected?.id == "new")
        #expect(PlacementOnboarding.nextUnacknowledgedProject(
            from: [existing],
            studentID: "student",
            acknowledgedProjectIDs: ["existing"]
        )?.id == nil)
    }

    @Test func acknowledgementForOneStudentDoesNotSelectAnotherStudentsProject() {
        let sharedProject = project("shared", createdAt: Date(timeIntervalSince1970: 1), students: ["alice", "bob"])

        #expect(PlacementOnboarding.nextUnacknowledgedProject(
            from: [sharedProject],
            studentID: "alice",
            acknowledgedProjectIDs: ["shared"]
        )?.id == nil)
        #expect(PlacementOnboarding.nextUnacknowledgedProject(
            from: [sharedProject],
            studentID: "bob",
            acknowledgedProjectIDs: []
        )?.id == "shared")
    }
}
