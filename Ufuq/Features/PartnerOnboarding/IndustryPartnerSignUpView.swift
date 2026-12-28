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
    @FocusState private var focused: Field?

    private enum Field: Hashable {
        case contactName, email, organizationName, jobTitle, phone, website, description, password, confirmation
    }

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
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Text(editing == nil ? "Create Your Partner Account" : "Update Your Registration")
                    .font(.title2.bold())
                statusCard
                formSection("Your details") {
                    field("Your name", text: $draft.contactName, focus: .contactName)
                        .textContentType(.name)
                    if resuming {
                        readOnlyField("Work email", value: draft.email)
                    } else {
                        field("Work email", text: $draft.email, focus: .email)
                            .textContentType(.emailAddress).keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }.disabled(authentication.busy)
                formSection("Organisation") {
                    field("Organisation name", text: $draft.organizationName, focus: .organizationName)
                        .textContentType(.organizationName)
                    field("Job title", text: $draft.jobTitle, focus: .jobTitle)
                        .textContentType(.jobTitle)
                    field("Phone (optional)", text: $draft.phone, focus: .phone)
                        .keyboardType(.phonePad).textContentType(.telephoneNumber)
                    field("Website (optional)", text: $draft.website, focus: .website)
                        .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    field("About your organisation", text: $draft.organizationDescription, focus: .description, multiline: true)
                        .textContentType(.none)
                }.disabled(authentication.busy)
                if !resuming {
                    formSection("Sign-in details") {
                        field("Password", text: $password, focus: .password, secure: true)
                            .textContentType(.newPassword)
                        field("Confirm password", text: $confirmation, focus: .confirmation, secure: true)
                            .textContentType(.newPassword)
                        if !password.isEmpty && password.count < 8 {
                            validation("Password must be at least 8 characters.")
                        } else if !confirmation.isEmpty && password != confirmation {
                            validation("Passwords do not match.")
                        }
                    }
                }
                if let message = draft.validationMessage, !draft.contactName.isEmpty {
                    Text(message).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
                if let error = authentication.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle").font(.footnote)
                }
                if editing == nil {
                    Text("A coordinator will review your registration before you can access Ufuq.")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
                footer
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, 24)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .navigationTitle(editing == nil ? "Partner signup" : "Edit registration")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if resuming && editing == nil { draft.email = Auth.auth().currentUser?.email ?? "" }
        }
        .navigationBarBackButtonHidden(authentication.busy)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(editing == nil ? "Coordinator approval" : "Registration details", systemImage: editing == nil ? "clock" : "person.crop.circle")
                .font(.headline)
            Text(editing == nil ? "Submit your company details for approval before accessing partner tools." : "Changes remain pending until reviewed by a coordinator.")
                .foregroundStyle(UfuqTheme.secondaryText)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.10))
    }

    private var footer: some View {
        Button(authentication.busy ? (editing == nil ? "Submitting…" : "Saving…") : (editing == nil ? "Submit registration →" : "Save changes →")) {
            focused = nil
            Task {
                if let editing {
                    if await authentication.updatePartnerRegistration(editing, draft: draft) { dismiss() }
                } else {
                    await authentication.registerPartner(draft, password: password)
                    if authentication.partnerRegistration != nil { password = ""; confirmation = "" }
                }
            }
        }
        .buttonStyle(UfuqPrimaryButtonStyle())
        .disabled(!canSubmit)
        .frame(maxWidth: 650).frame(maxWidth: .infinity)

    }

    private func formSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(UfuqTheme.action)
                    .frame(width: 4, height: 26).accessibilityHidden(true)
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            }
            .padding(.top, 8)
            content()
        }
    }

    private func field(_ title: String, text: Binding<String>, focus: Field, multiline: Bool = false, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.subheadline.weight(.semibold))
            Group {
                if secure {
                    SecureField(title, text: text)
                } else {
                    TextField(title, text: text, axis: multiline ? .vertical : .horizontal)
                        .lineLimit(multiline ? 3...Int.max : 1...1)
                }
            }
            .focused($focused, equals: focus)
            .padding(14).frame(minHeight: 48)
            .ufuqGlass(radius: UfuqTheme.controlRadius)
            .overlay {
                if focused == focus {
                    RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        .strokeBorder(UfuqTheme.action, lineWidth: 2).allowsHitTesting(false)
                }
            }
            .accessibilityLabel(title)
        }
    }

    private func readOnlyField(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.subheadline.weight(.semibold))
            HStack(spacing: UfuqTheme.contentSpacing) {
                Text(value).textSelection(.enabled)
                Spacer(minLength: 0)
                Image(systemName: "lock").font(.footnote).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.horizontal, 14)
            .foregroundStyle(UfuqTheme.secondaryText)
            .background(UfuqTheme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(UfuqTheme.border).allowsHitTesting(false)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), read only, \(value)")
        }
    }

    private func validation(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
}
