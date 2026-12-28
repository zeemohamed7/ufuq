import Foundation
import Testing
@testable import UfuqModels

private func cleanupApplication(_ status: ApplicationStatus, deadline: Date? = nil) -> Application {
    Application(id: "application", opportunityID: "opportunity", studentID: "student", snapshot: nil,
                motivation: "", relevantExperience: "", consentedAt: nil, status: status,
                submittedAt: nil, createdAt: .distantPast, updatedAt: .distantPast,
                offer: deadline.map { PlacementOffer(terms: "Placement terms", responseDeadline: $0) })
}

@Test func expiredOffersCloseOnlyAfterTheirDeadline() {
    let now = Date(timeIntervalSince1970: 1000)
    for deadline in [now, now.addingTimeInterval(-1)] {
        #expect(ApplicationCleanup.shouldReject(cleanupApplication(.offered, deadline: deadline),
                                                capacity: 3, acceptedCount: 0, now: now))
    }
    #expect(!ApplicationCleanup.shouldReject(cleanupApplication(.offered, deadline: now.addingTimeInterval(1)),
                                             capacity: 1, acceptedCount: 1, now: now))
    #expect(!ApplicationCleanup.shouldReject(cleanupApplication(.offered), capacity: 1, acceptedCount: 1, now: now))
}

@Test func acceptedPlacementsCloseWaitingCandidatesButNotFinalApplications() {
    let now = Date()
    for status in [ApplicationStatus.submitted, .reviewing, .shortlisted] {
        #expect(ApplicationCleanup.shouldReject(cleanupApplication(status), capacity: 2, acceptedCount: 2, now: now))
        #expect(!ApplicationCleanup.shouldReject(cleanupApplication(status), capacity: 2, acceptedCount: 1, now: now))
        #expect(!ApplicationCleanup.shouldReject(cleanupApplication(status), capacity: nil, acceptedCount: 2, now: now))
        #expect(!ApplicationCleanup.shouldReject(cleanupApplication(status), capacity: 0, acceptedCount: 2, now: now))
    }
    for status in [ApplicationStatus.draft, .accepted, .declined, .rejected, .withdrawn] {
        #expect(!ApplicationCleanup.shouldReject(cleanupApplication(status, deadline: .distantPast),
                                                 capacity: 1, acceptedCount: 1, now: now))
    }
}
