import Foundation
import Testing
import UfuqModels

@Test func filePermissionsFollowRoleAssignmentAndStatus() {
    var project = Project(id: "p", opportunityID: "o", title: "Test", studentIDs: ["s"], supervisorIDs: ["t"],
                          industryPartnerIDs: ["ip"], coordinatorIDs: ["c"], cohortID: "a", journeyTemplateID: "j",
                          status: .active, createdAt: Date(), completedAt: nil)
    #expect(project.canUploadFiles(uid: "t", role: .supervisor))
    #expect(project.canUploadFiles(uid: "ip", role: .industryPartner))
    #expect(!project.canUploadFiles(uid: "ip", role: .supervisor))
    #expect(!project.canUploadFiles(uid: "c", role: .coordinator))
    #expect(project.canUploadFiles(uid: "s", role: .student))
    #expect(!project.canUploadFiles(uid: "other", role: .student))
    #expect(!project.canUploadFiles(uid: "t", role: .student))
    project.supervisorIDs = []
    #expect(!project.canUploadFiles(uid: "t", role: .supervisor))
    project.status = .completed
    #expect(!project.canUploadFiles(uid: "s", role: .student))
    #expect(!project.canUploadFiles(uid: "ip", role: .industryPartner))
}

@Test func projectFileNamesAndOpportunityDraftValidation() {
    #expect(ProjectFile.validName("Placement brief.PDF"))
    for name in ["../file.pdf", ".pdf", "test.jpg", "one\ntwo.pdf", String(repeating: "a", count: 252) + ".pdf"] {
        #expect(!ProjectFile.validName(name))
    }
    var draft = OpportunityDraft()
    #expect(draft.validationMessage == nil)
    draft.objectives = String(repeating: "a", count: 5001)
    #expect(draft.validationMessage != nil)
}
