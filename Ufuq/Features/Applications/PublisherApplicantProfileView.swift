import SwiftUI
import UfuqModels

/// Loads the current profile through the application-scoped partner permission.
struct PublisherApplicantProfileView: View {
    @Bindable var store: PublisherApplicationsViewModel
    let applicationID: String
    @State private var cvPreview: CVPreviewSource?
    @State private var profileStore = PublisherApplicantProfileViewModel()

    var body: some View {
        WorkspacePage(title: "Applicant Profile") {
            if profileStore.loading { UfuqPageLoadingView("Loading profile…") }
            if let profile = profileStore.profile, let student = profileStore.student {
                DirectoryPersonSummary(userID: student.id, name: student.displayName, avatarURL: student.avatar?.secureURL) {
                    if let application = store.applications.first(where: { $0.id == applicationID }) {
                        SupervisionStatusBadge(text: application.status.publisherTitle, color: application.status.indicatorColor)
                    }
                } details: {
                    DirectoryDetailRow("Programme", profile.programme, symbol: "graduationcap")
                    if !profile.contactEmail.isEmpty {
                        Divider()
                        DirectoryDetailRow("Contact email", profile.contactEmail, symbol: "envelope")
                    }
                    Divider()
                    DirectoryStudentProfileRows(profile: profile) {
                        if let cv = profile.cv {
                            if cv.downloadURL != nil || cv.uploadedBy == store.account.id {
                                CVAttachmentRow(fileName: cv.fileName) {
                                    cvPreview = CVPreviewSource(document: cv)
                                }
                            } else {
                                DirectoryDetailRow("CV", cv.fileName, symbol: "doc.text")
                                Text("This older private CV is not available for partner preview.")
                                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                            }
                        } else {
                            DirectoryDetailRow("CV", "Not added", symbol: "doc.text")
                        }
                    }
                }
                DirectoryEmailButton(address: profile.contactEmail, title: "Email applicant")
            } else if let error = profileStore.errorMessage {
                ContentUnavailableView {
                    Label("Unable to Load Profile", systemImage: "person.crop.circle.badge.exclamationmark")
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
