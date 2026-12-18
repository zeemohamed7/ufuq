import Testing
import UfuqModels

@Test func applicationSectionsCoverTheEntireLifecycle() {
    #expect(ApplicationStatus.draft.section == .drafts)
    for status in [ApplicationStatus.submitted, .reviewing, .shortlisted] {
        #expect(status.section == .active)
        #expect(status.canWithdraw)
    }
    for status in [ApplicationStatus.accepted, .rejected, .declined, .withdrawn] {
        #expect(status.section == .history)
        #expect(!status.canWithdraw)
    }
    #expect(ApplicationStatus.offered.section == .active)
    #expect(!ApplicationStatus.offered.canWithdraw)
    #expect(!ApplicationStatus.draft.canWithdraw)
}
