import SwiftUI
import UfuqModels

/// Loads the current profile through the application-scoped partner permission.
struct PublisherApplicantProfileView: View {
    @Bindable var store: PublisherApplicationsViewModel
    let applicationID: String
    @State private var cvPreview: CVPreviewSource?
    @State private var profileStore = PublisherApplicantProfileViewModel()

    var body: some View {
        WorkspacePage(title: "Applicant profile") {
            if profileStore.loading { ProgressView("Loading profile…") }
            if let profile = profileStore.profile, let student = profileStore.student {
                UfuqCard {
                    Label("Applicant", systemImage: "person.crop.circle")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(student.displayName).font(.title2.weight(.semibold))
                    Text(profile.programme).font(.subheadline)
                }

                if !profile.introduction.isEmpty {
                    UfuqCard {
                        Text("About").font(.headline)
                        Text(profile.introduction).font(.subheadline)
                    }
                }
                if !profile.interests.isEmpty {
                    UfuqCard {
                        Text("Interests").font(.headline)
                        Text(profile.interests.joined(separator: ", ")).font(.subheadline)
                    }
                }
                if let goal = profile.developmentGoal {
                    UfuqCard {
                        Text("Development goal").font(.headline)
                        Text(goal.applicationTitle).font(.subheadline)
                    }
                }
                if !profile.contactEmail.isEmpty {
                    UfuqCard {
                        Text("Contact email").font(.headline)
                        Text(profile.contactEmail).font(.subheadline).textSelection(.enabled)
                    }
                }
                UfuqCard {
                    Text("Skills").font(.headline)
                    if profile.skills.isEmpty {
                        Text("No skills added.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        ForEach(profile.skills, id: \.self) { skill in
                            Label(skill.applicationTitle, systemImage: "checkmark.circle")
                                .font(.subheadline)
                        }
                    }
                }

                UfuqCard {
                    Text("CV").font(.headline)
                    if let cv = profile.cv {
                        Label(cv.fileName, systemImage: "doc.text").font(.subheadline)
                        if cv.downloadURL != nil || cv.uploadedBy == store.account.id {
                            Button { cvPreview = CVPreviewSource(document: cv) } label: {
                                Label("Preview CV", systemImage: "eye")
                            }
                            .buttonStyle(WorkspaceActionStyle())
                        } else {
                            Text("This older private CV is not available for partner preview.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("No CV uploaded.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } else if let error = profileStore.errorMessage {
                ContentUnavailableView {
                    Label("Unable to load profile", systemImage: "person.crop.circle.badge.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { Task { await load() } }.frame(minHeight: 44)
                }
            }
        }
        .task(id: applicationID) { await load() }
        .refreshable { await load() }
        .sheet(item: $cvPreview) { source in
            CVPreviewSheet(source: source, uid: store.account.id)
        }
    }

    private func load() async {
        cvPreview = nil
        await profileStore.load(applicationID: applicationID, partnerID: store.account.id)
    }
}
