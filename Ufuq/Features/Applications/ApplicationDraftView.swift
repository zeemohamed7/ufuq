import SwiftUI
import UfuqModels

struct ApplicationDraftView: View {
    @Environment(DemoSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let opportunity: Opportunity
    @State private var motivation = ""
    @State private var experience = ""
    @State private var includeCV = false
    @State private var consent = false
    @State private var reviewing = false
    @State private var saved = false
    @State private var submissionFailed = false

    private var application: Application? { session.applications.application(for: opportunity.id) }
    private var submitted: Bool { application?.status == .submitted }
    private var canReview: Bool {
        !motivation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (!opportunity.cvRequired || includeCV)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text(opportunity.title).font(.title2.bold())
                Text(opportunity.organizationName).foregroundStyle(.secondary)
                if submitted {
                    UfuqCard {
                        Label("Application submitted", systemImage: "checkmark.circle").font(.headline)
                        Text("Your demo application is now in My applications.")
                        if let date = application?.submittedAt { Text(date, style: .date).foregroundStyle(.secondary) }
                    }
                    Button("Done") { dismiss() }.buttonStyle(UfuqPrimaryButtonStyle())
                } else if reviewing {
                    review
                } else {
                    form
                }
                Text("Demo mode · Drafts and submissions reset when you leave demo mode or close the app.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
        }
        .background(UfuqTheme.background)
        .navigationTitle(submitted ? "Submitted" : reviewing ? "Review application" : "Application form")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let application {
                motivation = application.motivation
                experience = application.relevantExperience
                includeCV = application.snapshot?.cv != nil
            }
        }
        .alert("Draft saved", isPresented: $saved) {
            Button("Continue editing", role: .cancel) { }
            Button("Done") { dismiss() }
        } message: { Text("Resume this draft from My applications or this opportunity.") }
        .alert("Unable to submit", isPresented: $submissionFailed) {
            Button("OK", role: .cancel) { }
        } message: { Text("Check the required fields, CV selection, consent, and opportunity availability.") }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            UfuqCard {
                Text("Your profile").font(.headline)
                Text(DemoApplications.profile.displayName)
                Text(DemoApplications.profile.programme).foregroundStyle(.secondary)
                Toggle("Include sample CV\(opportunity.cvRequired ? " (required)" : "")", isOn: $includeCV)
                Text("Sample_CV.pdf is a demo selection. Profile CV uploads will be connected later.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            UfuqCard {
                Text("Motivation (required)").font(.headline)
                TextField("Why are you interested in this opportunity?", text: $motivation, axis: .vertical)
                    .lineLimit(4...10).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Motivation, required")
                Text("Relevant experience (optional)").font(.headline)
                TextField("Describe relevant projects, skills, or experience", text: $experience, axis: .vertical)
                    .lineLimit(4...10).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Relevant experience, optional")
            }
            Button("Review application") {
                saveDraft()
                consent = false
                reviewing = true
            }.buttonStyle(UfuqPrimaryButtonStyle()).disabled(!canReview)
            Button("Save draft") { saveDraft(); saved = true }
                .buttonStyle(.bordered).frame(minHeight: 44)
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            UfuqCard {
                Text("Profile shared with the publisher").font(.headline)
                Text(DemoApplications.profile.displayName)
                Text(DemoApplications.profile.programme)
                Text("Skills · Technology, Teamwork")
                Text(includeCV ? "CV · Sample_CV.pdf (demo)" : "CV · None selected")
            }
            UfuqCard {
                Text("Motivation").font(.headline)
                Text(motivation)
                if !experience.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Relevant experience").font(.headline)
                    Text(experience)
                }
            }
            Toggle("I consent to sharing this profile, selected CV, and application with the opportunity publisher.", isOn: $consent)
            Button("Submit demo application") {
                submissionFailed = !session.applications.submit(opportunity: opportunity, consent: consent)
            }.buttonStyle(UfuqPrimaryButtonStyle()).disabled(!consent)
            Button("Edit application") { reviewing = false }
                .buttonStyle(.bordered).frame(minHeight: 44)
        }
    }

    private func saveDraft() {
        session.applications.save(opportunityID: opportunity.id, motivation: motivation,
                                  experience: experience, includeCV: includeCV)
    }
}
