import SwiftUI
import UIKit
import UfuqModels

struct EditProfileView: View {
    @Bindable var viewModel: ProfileViewModel
    @Environment(\.showSuccess) private var showSuccess
    @Environment(\.dismiss) private var dismiss
    @State private var startedEditing = false
    @FocusState private var focused: String?

    private var introTooLong: Bool {
        viewModel.draftIntroduction.count > ProfileViewModel.introductionLimit
    }

    private func dismissKeyboard() {
        focused = nil
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

    var body: some View {
        WorkspaceForm {
            ProfilePhotoPicker()
            studentSummary
            progress
            contactSection
            aboutSection
            recommendationsSection
        }
        .workspaceScreenTitle("Edit profile", presentation: .pushed)
        .onAppear {
            guard !startedEditing else { return }
            viewModel.startEditing()
            startedEditing = true
        }
        .disabled(viewModel.saving)
        .protectFormEdits(startedEditing && viewModel.hasProfileEdits, saving: viewModel.saving)
        .formKeyboardDone { focused = nil }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }
    
    private func heading(_ title: String) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(UfuqTheme.action)
                .frame(width: 4, height: 26)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 8)
    }

    private func field(_ title: String, prompt: String, text: Binding<String>,
                       keyboard: UIKeyboardType = .default,
                       multiline: Bool = false, next: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(prompt, text: text, axis: multiline ? .vertical : .horizontal)
                .lineLimit(multiline ? 4...Int.max : 1...1)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .default ? .sentences : .never)
                .autocorrectionDisabled(keyboard != .default)
                .focused($focused, equals: title)
                .submitLabel(multiline ? .return : (next == nil ? .done : .next))
                .onSubmit { if !multiline { focused = next } }
                .accessibilityLabel(title)
                .padding(14)
                .frame(minHeight: 48)
                .ufuqGlass(radius: 12)
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(focused == title ? UfuqTheme.action : UfuqTheme.border,
                                lineWidth: focused == title ? 2 : 1)
                }
        }
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // Contact & links, About you, Recommendations.
    // Recommendations is a choice, so it counts as complete either way.
    private var sectionDone: [Bool] {
        [
            viewModel.githubError == nil && viewModel.linkedInError == nil,
            !isBlank(viewModel.draftIntroduction) && !introTooLong
                && !isBlank(viewModel.draftInterests),
            true
        ]
    }

    private var progress: some View {
        let done = sectionDone
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(done.filter { $0 }.count) of \(done.count) sections complete")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            HStack(spacing: 4) {
                ForEach(done.indices, id: \.self) { index in
                    Capsule()
                        .fill(done[index] ? UfuqTheme.action : UfuqTheme.border)
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Recommendations")
            Toggle("Use my profile for recommendations", isOn: $viewModel.draftConsent)
                .tint(UfuqTheme.action)
                .frame(minHeight: 44)
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let error = viewModel.saveError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(UfuqTheme.destructive)
            }
            Button {
                dismissKeyboard()
                Task {
                    if await viewModel.save() {
                        showSuccess("Profile updated")
                        dismiss()
                    }
                }
            } label: {
                if viewModel.saving {
                    ProgressView()
                } else {
                    Text("Save changes")
                }
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(!viewModel.canSave)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(UfuqTheme.background)
        .overlay(alignment: .top) { Divider() }
    }
    
    private var studentSummary: some View {
        Text("\(viewModel.profile?.studentNumber ?? "—") · \(viewModel.profile?.programme ?? "—")")
            .font(.subheadline)
            .foregroundStyle(UfuqTheme.secondaryText)
    }

    private var contactSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Contact & links")
            ProfileReadOnlyField(title: "Contact email",
                                 value: viewModel.profile?.contactEmail ?? viewModel.account.email)
            field("GitHub", prompt: "github.com/username",
                  text: $viewModel.draftGitHub, keyboard: .URL, next: "LinkedIn")
            if let error = viewModel.githubError { validation(error) }
            field("LinkedIn", prompt: "linkedin.com/in/username",
                  text: $viewModel.draftLinkedIn, keyboard: .URL, next: "About me")
            if let error = viewModel.linkedInError { validation(error) }
        }
    }
    
    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("About you")
            ProfileReadOnlyField(title: "Your name", value: viewModel.account.displayName)
            VStack(alignment: .leading, spacing: 8) {
                field("About me", prompt: "A short introduction in your own words",
                      text: $viewModel.draftIntroduction, multiline: true)
                Text("\(viewModel.draftIntroduction.count) / \(ProfileViewModel.introductionLimit) characters")
                    .font(.footnote)
                    .foregroundStyle(introTooLong ? UfuqTheme.destructive : UfuqTheme.secondaryText)
            }
            field("Interests (separated by commas)", prompt: "Mobile apps, Accessibility",
                  text: $viewModel.draftInterests)
            if viewModel.tooManyInterests { validation("Enter up to 30 interests.") }
        }
    }

    private func validation(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(UfuqTheme.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
    
}
