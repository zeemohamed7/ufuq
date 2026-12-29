import SwiftUI
import UfuqModels

struct PartnerEditProfileView: View {
    let account: UserAccount
    let original: PartnerOrganization
    let onSaved: (PartnerOrganization) -> Void

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.showSuccess) private var showSuccess
    @Environment(\.dismiss) private var dismiss
    @State private var contactName: String
    @State private var organizationName: String
    @State private var jobTitle: String
    @State private var phone: String
    @State private var website: String
    @State private var organizationDescription: String
    @State private var saving = false
    @State private var errorMessage: String?

    init(account: UserAccount, organization: PartnerOrganization,
         onSaved: @escaping (PartnerOrganization) -> Void) {
        self.account = account
        self.original = organization
        self.onSaved = onSaved
        _contactName = State(initialValue: account.displayName)
        _organizationName = State(initialValue: organization.organizationName)
        _jobTitle = State(initialValue: organization.jobTitle)
        _phone = State(initialValue: organization.phone)
        _website = State(initialValue: organization.website)
        _organizationDescription = State(initialValue: organization.organizationDescription)
    }

    // MARK: - Validation

    private func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameError: String? {
        let name = clean(contactName)
        if name.isEmpty { return "Enter your name." }
        if name.count > 120 { return "Use 120 characters or fewer." }
        if name.contains("@") { return "Enter your name rather than an email address." }
        return nil
    }
    private var organisationError: String? {
        let value = clean(organizationName)
        if value.isEmpty { return "Enter your organisation's name." }
        return value.count > 200 ? "Use 200 characters or fewer." : nil
    }
    private var jobTitleError: String? {
        let value = clean(jobTitle)
        if value.isEmpty { return "Enter your job title." }
        return value.count > 120 ? "Use 120 characters or fewer." : nil
    }
    private var phoneError: String? {
        clean(phone).count > 40 ? "Use 40 characters or fewer." : nil
    }
    /// Adds https:// when it is missing. Empty is allowed.
    private var normalisedWebsite: String {
        let value = clean(website)
        if value.isEmpty || value.hasPrefix("https://") { return value }
        if value.hasPrefix("http://") { return value }
        return "https://" + value
    }
    private var websiteError: String? {
        let value = normalisedWebsite
        if value.isEmpty { return nil }
        if !value.hasPrefix("https://") { return "Use a secure link that starts with https://" }
        if value.count > 500 || value.contains(" ") { return "Enter a valid website address." }
        return nil
    }
    private var descriptionError: String? {
        let value = clean(organizationDescription)
        if value.isEmpty { return "Tell students a little about your organisation." }
        return value.count > 2000 ? "Use 2,000 characters or fewer." : nil
    }

    private var draft: PartnerOrganization {
        PartnerOrganization(
            organizationName: clean(organizationName), jobTitle: clean(jobTitle),
            phone: clean(phone), website: normalisedWebsite,
            organizationDescription: clean(organizationDescription))
    }

    private var hasErrors: Bool {
        [nameError, organisationError, jobTitleError, phoneError, websiteError, descriptionError]
            .contains { $0 != nil }
    }
    private var hasChanges: Bool {
        draft != original || clean(contactName) != account.displayName
    }
    private var canSave: Bool { !saving && !hasErrors && hasChanges }

    // MARK: - Body

    var body: some View {
        WorkspacePage(title: "Edit profile") {
            ProfilePhotoPicker()
            section("About you")
            field("Your name", $contactName, prompt: "Full name", error: nameError)
                .textContentType(.name)
            field("Job title", $jobTitle, prompt: "For example, Engineering Manager", error: jobTitleError)
                .textContentType(.jobTitle)
            field("Phone", $phone, prompt: "Optional", error: phoneError)
                .textContentType(.telephoneNumber)
                .keyboardType(.phonePad)

            section("Your organisation").padding(.top, UfuqTheme.contentSpacing)
            field("Organisation name", $organizationName, prompt: "Organisation", error: organisationError)
                .textContentType(.organizationName)
            field("Website", $website, prompt: "Optional, for example https://example.com", error: websiteError)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            ProfileFormField(
                title: "About the organisation", text: $organizationDescription,
                prompt: "What does your organisation do?", axis: .vertical, lines: 4...10,
                error: descriptionError, counter: 2000)
                .disabled(saving)

            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
            Button {
                save()
            } label: {
                Text(saving ? "Saving…" : "Save changes").frame(maxWidth: .infinity)
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(!canSave)
            .padding(.top, UfuqTheme.contentSpacing)
        }
    }

    private func section(_ title: String) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(UfuqTheme.action)
                .frame(width: 4, height: 26).accessibilityHidden(true)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
        }
    }

    private func field(_ title: String, _ text: Binding<String>, prompt: String,
                       error: String?) -> some View {
        ProfileFormField(title: title, text: text, prompt: prompt, error: error).disabled(saving)
    }

    private func save() {
        saving = true
        errorMessage = nil
        let name = clean(contactName)
        let details = draft
        Task {
            defer { saving = false }
            do {
                try await RoleProfileService.savePartner(
                    uid: account.id, displayName: name, organization: details)
                authentication.updateLocalProfile(displayName: name, introduction: nil)
                onSaved(details)
                showSuccess("Profile updated")
                dismiss()
            } catch {
                errorMessage = RoleProfileService.message(for: error)
            }
        }
    }
}
