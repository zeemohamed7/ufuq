import SwiftUI
import UfuqModels

struct CoordinatorEditProfileView: View {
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

    private var canSave: Bool {
        !saving && introduction.count <= 1000 &&
            introduction.trimmingCharacters(in: .whitespacesAndNewlines) != (account.introduction ?? "")
    }

    var body: some View {
        WorkspaceForm {
            ProfilePhotoPicker()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(UfuqTheme.action)
                        .frame(width: 4, height: 26)
                        .accessibilityHidden(true)
                    Text("About you").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                }
                ProfileReadOnlyField(title: "Display name", value: account.displayName)
                ProfileReadOnlyField(title: "Email", value: account.email)
            }
            .padding(.top, UfuqTheme.contentSpacing)

            VStack(alignment: .leading, spacing: 8) {
                Text("Description").font(.subheadline.weight(.semibold))
                TextField("Tell people a little about yourself", text: $introduction, axis: .vertical)
                    .lineLimit(4...8)
                    .padding(14)
                    .ufuqGlass(radius: 12, interactive: true)
                    .focused($editingIntroduction)
                    .disabled(saving)
                    .accessibilityLabel("Description")
                Text("\(introduction.count) / 1,000")
                    .font(.caption)
                    .foregroundStyle(introduction.count > 1000 ? UfuqTheme.destructive : .secondary)
            }
            .padding(.top, UfuqTheme.contentSpacing)

            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
            Button {
                guard canSave else { return }
                saving = true
                errorMessage = nil
                Task {
                    defer { saving = false }
                    do {
                        try await authentication.updateCoordinatorIntroduction(introduction)
                        showSuccess("Profile updated")
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
            } label: {
                Text(saving ? "Saving…" : "Save changes")
                    .frame(maxWidth: .infinity)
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
}
