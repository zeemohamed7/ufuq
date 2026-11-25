import Foundation
import Observation
import UfuqModels

@Observable
final class DemoApplications {
    private(set) var records: [Application] = []

    static let profile = ApplicantSnapshot(
        displayName: "Demo student", programme: "Bachelor of ICT",
        skills: [.technology, .teamwork], cv: nil)
    static let sampleCV = DocumentReference(
        id: "demo-cv-v1", storagePath: "demo/sample-cv-v1.pdf", fileName: "Sample_CV.pdf",
        contentType: "application/pdf", byteCount: 0, uploadedBy: "demo-student",
        uploadedAt: Date(timeIntervalSince1970: 1_794_787_200))

    func application(for opportunityID: String) -> Application? {
        records.first { $0.opportunityID == opportunityID }
    }

    func save(opportunityID: String, motivation: String, experience: String, includeCV: Bool) {
        let existing = application(for: opportunityID)
        guard existing == nil || existing?.status == .draft else { return }
        let now = Date()
        var snapshot = Self.profile
        snapshot.cv = includeCV ? Self.sampleCV : nil
        let draft = Application(
            id: existing?.id ?? UUID().uuidString, opportunityID: opportunityID,
            studentID: "demo-student", snapshot: snapshot, motivation: motivation,
            relevantExperience: experience, consentedAt: nil, status: .draft,
            submittedAt: nil, createdAt: existing?.createdAt ?? now, updatedAt: now)
        records.removeAll { $0.opportunityID == opportunityID }
        records.append(draft)
    }

    func submit(opportunity: Opportunity, consent: Bool) -> Bool {
        guard consent, opportunity.status == .published,
              opportunity.applicationDeadline.map({ $0 > Date() }) ?? true,
              let index = records.firstIndex(where: { $0.opportunityID == opportunity.id }),
              records[index].status == .draft,
              !records[index].motivation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              records[index].snapshot != nil,
              !opportunity.cvRequired || records[index].snapshot?.cv != nil else { return false }
        let now = Date()
        records[index].status = .submitted
        records[index].consentedAt = now
        records[index].submittedAt = now
        records[index].updatedAt = now
        return true
    }
}
