import FirebaseAuth
import SwiftUI
import UfuqModels

struct IndustryPartnerSignUpView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.dismiss) private var dismiss
    let resuming: Bool
    let editing: IndustryPartnerRegistration?
    @State private var draft = PartnerRegistrationDraft()
    @State private var password = ""
    @State private var confirmation = ""

    init(resuming: Bool, editing: IndustryPartnerRegistration? = nil) {
        self.resuming = resuming || editing != nil
        self.editing = editing
        _draft = State(initialValue: editing.map(PartnerRegistrationDraft.init(registration:)) ?? PartnerRegistrationDraft())
    }

    private var canSubmit: Bool {
        FirebaseBootstrap.status == .ready && !authentication.busy && draft.validationMessage == nil &&
        (resuming || (password.count >= 8 && password == confirmation))
    }

    var body: some View {
        WorkspacePage(title: editing == nil ? "Industry partner signup" : "Edit registration") {
            if editing == nil { Text("Create your partner account").font(.title2.weight(.semibold)) }
            UfuqCard {
                field("Your name", text: $draft.contactName).textContentType(.name)
                if resuming {
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        Text("Work email").font(.subheadline.weight(.medium))
                        HStack {
                            Text(draft.email).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                                .accessibilityLabel("Work email, read only, \(draft.email)")
                            Spacer(minLength: 0)
                            
                        }
                        .padding(UfuqTheme.contentSpacing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    }
                } else {
                    field("Work email", text: $draft.email)
                        .textContentType(.emailAddress).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                field("Organisation", text: $draft.organizationName).textContentType(.organizationName)
                field("Job title", text: $draft.jobTitle).textContentType(.jobTitle)
                field("Phone (optional)", text: $draft.phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                field("Website (optional)", text: $draft.website)
                    .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("About your organisation").font(.subheadline.weight(.medium))
                TextField("What does your organisation do?", text: $draft.organizationDescription, axis: .vertical)
                    .lineLimit(3...6).padding(UfuqTheme.contentSpacing)
                    .background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                if !resuming {
                    Text("Password").font(.subheadline.weight(.medium))
                    SecureField("At least 8 characters", text: $password).textContentType(.newPassword)
                        .padding(UfuqTheme.contentSpacing)
                        .background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    Text("Confirm password").font(.subheadline.weight(.medium))
                    SecureField("Repeat your password", text: $confirmation).textContentType(.newPassword)
                        .padding(UfuqTheme.contentSpacing)
                        .background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                }
            }
            .disabled(authentication.busy)
            if let message = draft.validationMessage, !draft.contactName.isEmpty {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if let error = authentication.errorMessage {
                Label(error, systemImage: "exclamationmark.circle").font(.footnote)
            }
            if editing == nil {
                Text("A coordinator will review your registration before you can access Ufuq.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button(authentication.busy ? (editing == nil ? "Submitting…" : "Saving…") : (editing == nil ? "Submit registration" : "Save changes")) {
                Task {
                    if let editing {
                        if await authentication.updatePartnerRegistration(editing, draft: draft) { dismiss() }
                    } else {
                        await authentication.registerPartner(draft, password: password)
                        if authentication.partnerRegistration != nil { password = ""; confirmation = "" }
                    }
                }
            }
            .buttonStyle(WorkspaceActionStyle(primary: true)).disabled(!canSubmit)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if resuming && editing == nil { draft.email = Auth.auth().currentUser?.email ?? "" }
        }
        .navigationBarBackButtonHidden(authentication.busy)
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.subheadline.weight(.medium))
            TextField(title, text: text).labelsHidden().accessibilityLabel(title)
                .padding(UfuqTheme.contentSpacing)
                .background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
        }
    }
}
