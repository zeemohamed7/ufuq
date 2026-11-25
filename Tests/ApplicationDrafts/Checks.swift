import Foundation
import UfuqModels

// Run with run.sh to exercise the app's demo store without Firebase or a simulator.
@main
struct ApplicationDraftChecks {
    static func main() {
        let store = DemoApplications()
        var opportunity = Opportunity(
            id: "test-opportunity", publisherID: "publisher", title: "Placement",
            organizationName: "Test", type: .clp, description: "Test", location: "Bahrain",
            arrangement: .hybrid, startDate: nil, endDate: nil, applicationDeadline: nil,
            capacity: 1, eligibility: "Students", cvRequired: true, supervisorID: nil,
            skillClusters: [], coverImage: nil, status: .published,
            createdAt: Date(), updatedAt: Date())

        store.save(opportunityID: opportunity.id, motivation: "", experience: "", includeCV: false)
        let draftID = store.records[0].id
        assert(!store.submit(opportunity: opportunity, consent: true), "Incomplete drafts cannot submit")
        store.save(opportunityID: opportunity.id, motivation: "   \n", experience: "", includeCV: true)
        assert(!store.submit(opportunity: opportunity, consent: true), "Whitespace is not motivation")
        store.save(opportunityID: opportunity.id, motivation: "Build experience", experience: "Project", includeCV: false)
        assert(!store.submit(opportunity: opportunity, consent: true), "Required CV must be selected")
        store.save(opportunityID: opportunity.id, motivation: "Build experience", experience: "Project", includeCV: true)
        assert(store.records.count == 1 && store.records[0].id == draftID, "Saving resumes the same draft")
        assert(store.records[0].submittedAt == nil && store.records[0].consentedAt == nil)
        assert(!store.submit(opportunity: opportunity, consent: false), "Consent is required")
        opportunity.status = .closed
        assert(!store.submit(opportunity: opportunity, consent: true), "Closed listings cannot receive applications")
        opportunity.status = .published
        opportunity.applicationDeadline = Date.distantPast
        assert(!store.submit(opportunity: opportunity, consent: true), "Expired listings cannot receive applications")
        opportunity.applicationDeadline = nil
        assert(store.submit(opportunity: opportunity, consent: true))
        assert(store.records[0].status == .submitted)
        assert(store.records[0].submittedAt != nil && store.records[0].consentedAt != nil)
        assert(store.records[0].snapshot?.cv?.id == DemoApplications.sampleCV.id)
        assert(!store.submit(opportunity: opportunity, consent: true), "Submission retries cannot create duplicates")
        store.save(opportunityID: opportunity.id, motivation: "Changed", experience: "", includeCV: false)
        assert(store.records[0].motivation == "Build experience", "Submitted snapshots cannot be edited")

        opportunity.id = "optional-cv"
        opportunity.cvRequired = false
        store.save(opportunityID: opportunity.id, motivation: "Research", experience: "", includeCV: false)
        assert(store.submit(opportunity: opportunity, consent: true), "Optional CV may be omitted")
        assert(store.records.count == 2)
        print("Application draft checks passed")
    }
}
