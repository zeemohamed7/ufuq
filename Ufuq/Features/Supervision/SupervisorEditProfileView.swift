import SwiftUI
import UfuqModels

struct SupervisorEditProfileView: View {
    let account: UserAccount
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.showSuccess) private var showSuccess
    @Environment(\.dismiss) private var dismiss
    @State private var introduction: String
    @FocusState private var editingIntroduction: Bool
    @State private var saving = false
    @State private var errorMessage: String?

    init(account: UserAccount) {
        self.account = account
        _introduction = State(initialValue: account.introduction ?? "")
    }

    private var cleaned: String { introduction.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { introduction.count > 1000 }
    private var canSave: Bool {
        !saving && !tooLong && cleaned != (account.introduction ?? "")
    }

    var body: some View {
        WorkspaceForm {
            ProfilePhotoPicker()
            VStack(alignment: .leading, spacing: 8) {
                Text("Name").font(.subheadline.weight(.semibold))
                HStack {
                    Text(account.displayName).foregroundStyle(UfuqTheme.secondaryText)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        .accessibilityHidden(true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(UfuqTheme.ink.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Name, \(account.displayName), locked")
                Text("Your name comes from the academic directory. Ask your coordinator if it needs to change.")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }

            ProfileFormField(
                title: "About me", text: $introduction,
                prompt: "Tell students a little about yourself",
                axis: .vertical, lines: 4...8,
                error: tooLong ? "Use 1,000 characters or fewer." : nil, counter: 1000)
                .focused($editingIntroduction)
                .disabled(saving)
                .padding(.top, UfuqTheme.contentSpacing)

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
        .workspaceScreenTitle("Edit profile", presentation: .pushed)
        .protectFormEdits(introduction != (account.introduction ?? ""), saving: saving)
        .scrollDismissesKeyboard(.interactively)
        .formKeyboardDone { editingIntroduction = false }
    }

    private func save() {
        guard canSave else { return }
        saving = true
        errorMessage = nil
        let text = cleaned
        Task {
            defer { saving = false }
            do {
                try await RoleProfileService.saveIntroduction(uid: account.id, text: text)
                authentication.updateLocalProfile(displayName: nil, introduction: text)
                showSuccess("Profile updated")
                dismiss()
            } catch {
                errorMessage = RoleProfileService.message(for: error)
            }
        }
    }
}
