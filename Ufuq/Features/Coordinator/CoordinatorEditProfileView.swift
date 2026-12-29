import SwiftUI
import UfuqModels

struct CoordinatorEditProfileView: View {
    let account: UserAccount
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.showSuccess) private var showSuccess
    @Environment(\.dismiss) private var dismiss
    @State private var displayName: String
    @State private var introduction: String
    @State private var saving = false
    @State private var errorMessage: String?
    @FocusState private var nameFocused: Bool

    init(account: UserAccount) {
        self.account = account
        _displayName = State(initialValue: account.displayName)
        _introduction = State(initialValue: account.introduction ?? "")
    }

    private var cleanedName: String {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !saving && !cleanedName.isEmpty && cleanedName.count <= 120 &&
            !cleanedName.contains("@") && introduction.count <= 1000 &&
            (cleanedName != account.displayName || introduction.trimmingCharacters(in: .whitespacesAndNewlines) != (account.introduction ?? ""))
    }

    var body: some View {
        WorkspacePage(title: "Edit profile") {
            ProfilePhotoPicker()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(UfuqTheme.action)
                        .frame(width: 4, height: 26)
                        .accessibilityHidden(true)
                    Text("About you").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                }
                Text("Display name").font(.subheadline.weight(.semibold))
                TextField("Your name", text: $displayName)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .focused($nameFocused)
                    .padding(14)
                    .frame(minHeight: 48)
                    .ufuqGlass(radius: 12, interactive: true)
                    .accessibilityLabel("Display name")
                    .disabled(saving)
                if cleanedName.count > 120 {
                    Text("Use 120 characters or fewer.")
                        .font(.footnote).foregroundStyle(UfuqTheme.destructive)
                } else if cleanedName.contains("@") {
                    Text("Enter your name rather than an email address.")
                        .font(.footnote).foregroundStyle(UfuqTheme.destructive)
                }
            }
            .padding(.top, UfuqTheme.contentSpacing)

            VStack(alignment: .leading, spacing: 8) {
                Text("Description").font(.subheadline.weight(.semibold))
                TextField("Tell people a little about yourself", text: $introduction, axis: .vertical)
                    .lineLimit(4...8)
                    .padding(14)
                    .ufuqGlass(radius: 12, interactive: true)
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
                nameFocused = false
                saving = true
                errorMessage = nil
                Task {
                    defer { saving = false }
                    do {
                        let changedIntroduction = introduction.trimmingCharacters(in: .whitespacesAndNewlines) != (account.introduction ?? "")
                        try await authentication.updateCoordinatorName(cleanedName, introduction: changedIntroduction ? introduction : nil)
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
    }
}
