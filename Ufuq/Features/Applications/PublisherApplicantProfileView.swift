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
            if profileStore.loading { UfuqLoadingView("Loading profile…") }
            if let profile = profileStore.profile, let student = profileStore.student {
                HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                    applicantAvatar(student)
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        Text(student.displayName)
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text(profile.programme).font(.subheadline).foregroundStyle(.secondary)
                        profileLinks(profile)
                    }
                    Spacer(minLength: 0)
                }

                if let cv = profile.cv {
                    if cv.downloadURL != nil || cv.uploadedBy == store.account.id {
                        CVAttachmentRow(fileName: cv.fileName) {
                            cvPreview = CVPreviewSource(document: cv)
                        }
                    } else {
                        profileSection("CV") {
                            Label(cv.fileName, systemImage: "doc.text").font(.subheadline)
                            Text("This older private CV is not available for partner preview.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Label("No CV uploaded", systemImage: "doc.text")
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                Divider()
                if !profile.introduction.isEmpty {
                    profileSection("About") {
                        Text(profile.introduction).font(.subheadline).lineSpacing(3)
                    }
                }
                if !profile.skills.isEmpty {
                    profileSection("Skills") {
                        Text(profile.skills.map(\.applicationTitle).joined(separator: " · "))
                            .font(.subheadline).lineSpacing(3)
                    }
                }
                if !profile.interests.isEmpty {
                    profileSection("Interests") {
                        Text(profile.interests.joined(separator: ", ")).font(.subheadline)
                    }
                }
                if let goal = profile.developmentGoal {
                    profileSection("Development Goal") {
                        Text(goal.applicationTitle).font(.subheadline)
                    }
                }
                if !profile.contactEmail.isEmpty {
                    profileSection("Contact Email") {
                        Text(profile.contactEmail).font(.subheadline).textSelection(.enabled)
                    }
                }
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

    private func profileSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    @ViewBuilder
    private func profileLinks(_ profile: StudentProfile) -> some View {
        let github = profile.githubURL.flatMap { ProfileLink.normalized($0, kind: .github) }.flatMap(URL.init(string:))
        let linkedIn = profile.linkedInURL.flatMap { ProfileLink.normalized($0, kind: .linkedIn) }.flatMap(URL.init(string:))
        if github != nil || linkedIn != nil {
            HStack(spacing: UfuqTheme.compactSpacing) {
                if let github { profileLink("GitHub", icon: "ProfileLink-github", url: github) }
                if let linkedIn { profileLink("LinkedIn", icon: "ProfileLink-linkedin", url: linkedIn) }
            }
        }
    }

    private func profileLink(_ name: String, icon: String, url: URL) -> some View {
        Link(destination: url) {
            Image(icon)
                .renderingMode(.template)
                .resizable().scaledToFit()
                .frame(width: 21, height: 21)
                .frame(width: 44, height: 44)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(UfuqTheme.action)
        .accessibilityLabel("Open \(name) profile")
    }

    private func applicantAvatar(_ student: UserAccount) -> some View {
        let url = student.avatar?.secureURL
        let initials = student.displayName.split(whereSeparator: { $0.isWhitespace })
            .prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
        return AsyncImage(url: url?.scheme == "https" ? url : nil) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(UfuqTheme.action.opacity(0.12))
                    if initials.isEmpty {
                        Image(systemName: "person.fill")
                    } else {
                        Text(initials).font(.headline)
                    }
                }
                .foregroundStyle(UfuqTheme.action)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private func load() async {
        cvPreview = nil
        await profileStore.load(applicationID: applicationID, partnerID: store.account.id)
    }
}
