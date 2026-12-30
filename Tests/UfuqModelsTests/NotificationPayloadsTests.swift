import Foundation
import Testing
@testable import UfuqModels

@Test func blockerNotificationIDsAreUniquePerProjectBlockerAndEvent() {
    let reported = BlockerNotificationContent.notificationID(projectID: "p1", blockerID: "b1", event: .reported)
    let escalated = BlockerNotificationContent.notificationID(projectID: "p1", blockerID: "b1", event: .escalated)
    let resolved = BlockerNotificationContent.notificationID(projectID: "p1", blockerID: "b1", event: .resolved)
    let otherProject = BlockerNotificationContent.notificationID(projectID: "p2", blockerID: "b1", event: .reported)

    #expect(reported == "p1_b1_reported")
    #expect(escalated == "p1_b1_escalated")
    #expect(resolved == "p1_b1_resolved")
    #expect(otherProject == "p2_b1_reported")
    #expect(Set([reported, escalated, resolved, otherProject]).count == 4)
}

@Test func blockerNotificationCopyAndRecipientsFollowLifecycleRules() {
    #expect(BlockerNotificationContent.title(for: .reported) == "Blocker reported")
    #expect(BlockerNotificationContent.title(for: .escalated) == "Blocker escalated")
    #expect(BlockerNotificationContent.title(for: .resolved) == "Blocker resolved")

    #expect(
        BlockerNotificationContent.message(for: .reported, projectTitle: " Smart Campus ")
            == "A student reported a blocker for Smart Campus."
    )
    #expect(
        BlockerNotificationContent.message(for: .escalated, projectTitle: "")
            == "A blocker was escalated for review."
    )
    #expect(
        BlockerNotificationContent.message(for: .resolved, projectTitle: "Smart Campus")
            == "A blocker for Smart Campus was marked as resolved."
    )

    let reportedRecipients = BlockerNotificationContent.recipientIDs(
        for: .reported,
        actorID: "stu-1",
        studentID: "stu-1",
        supervisorIDs: ["sup-1", "sup-1", "sup-2", ""],
        coordinatorIDs: ["coord-1"],
        cohortCoordinatorID: "coord-cohort",
        isEscalated: false
    )
    #expect(reportedRecipients == ["sup-1", "sup-2"])

    let fallbackEscalationRecipients = BlockerNotificationContent.recipientIDs(
        for: .escalated,
        actorID: "sup-1",
        studentID: "stu-1",
        supervisorIDs: ["sup-1"],
        coordinatorIDs: [],
        cohortCoordinatorID: "coord-cohort",
        isEscalated: true
    )
    #expect(fallbackEscalationRecipients == ["coord-cohort"])

    let supervisorResolvedRecipients = BlockerNotificationContent.recipientIDs(
        for: .resolved,
        actorID: "sup-1",
        studentID: "stu-1",
        supervisorIDs: ["sup-1", "sup-2"],
        coordinatorIDs: ["coord-1"],
        cohortCoordinatorID: nil,
        isEscalated: false
    )
    #expect(supervisorResolvedRecipients == ["stu-1"])

    let coordinatorResolvedEscalatedRecipients = BlockerNotificationContent.recipientIDs(
        for: .resolved,
        actorID: "coord-1",
        studentID: "stu-1",
        supervisorIDs: ["sup-1", "sup-2", "coord-1"],
        coordinatorIDs: ["coord-1"],
        cohortCoordinatorID: nil,
        isEscalated: true
    )
    #expect(coordinatorResolvedEscalatedRecipients == ["stu-1", "sup-1", "sup-2"])
}

@Test func partnerDecisionNotificationsDistinguishStageAndRecipientRole() {
    #expect(
        PartnerDecisionNotificationContent.notificationID(submissionID: "sub-1", kind: .proposalApproval)
            == "sub-1_partnerApproved"
    )
    #expect(
        PartnerDecisionNotificationContent.notificationID(submissionID: "sub-1", kind: .finalSignOff)
            == "sub-1_partnerSignedOff"
    )

    #expect(PartnerDecisionNotificationContent.title(for: .proposalApproval) == "Partner approved proposal")
    #expect(PartnerDecisionNotificationContent.title(for: .finalSignOff) == "Partner final sign-off")

    #expect(
        PartnerDecisionNotificationContent.message(
            for: .proposalApproval,
            partnerName: " Hamed ",
            projectTitle: " Network Monitor ",
            recipientIsStudent: true
        ) == "Hamed approved your project proposal for Network Monitor."
    )
    #expect(
        PartnerDecisionNotificationContent.message(
            for: .proposalApproval,
            partnerName: "Hamed",
            projectTitle: "Network Monitor",
            recipientIsStudent: false
        ) == "Hamed approved the project proposal for Network Monitor."
    )
    #expect(
        PartnerDecisionNotificationContent.message(
            for: .finalSignOff,
            partnerName: "",
            projectTitle: "Network Monitor",
            recipientIsStudent: true
        ) == "An industry partner signed off on your final delivery for Network Monitor."
    )
    #expect(
        PartnerDecisionNotificationContent.message(
            for: .finalSignOff,
            partnerName: "Hamed",
            projectTitle: "",
            recipientIsStudent: false
        ) == "Hamed signed off on the final delivery."
    )

    let recipients = PartnerDecisionNotificationContent.recipientIDs(
        studentID: "stu-1",
        supervisorIDs: ["sup-1", "stu-1", "partner-1", "sup-2"],
        partnerID: "partner-1"
    )
    #expect(recipients == ["stu-1", "sup-1", "sup-2"])
}
