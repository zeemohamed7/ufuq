import SwiftUI
import UfuqModels

struct EditProfileView: View {
    @Bindable var viewModel: ProfileViewModel
    @Environment(\.showSuccess) private var showSuccess
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: String?

    private var introTooLong: Bool {
        viewModel.draftIntroduction.count > ProfileViewModel.introductionLimit
    }

    var body: some View {
        WorkspacePage(title: "Edit profile") {
            ProfilePhotoPicker()
            studentSummary
            progress
            contactSection
            aboutSection
            skillsSection
            recommendationsSection
        }
        .onAppear { viewModel.startEditing() }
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
                       multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(prompt, text: text, axis: multiline ? .vertical : .horizontal)
                .lineLimit(multiline ? 4...Int.max : 1...1)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .default ? .sentences : .never)
                .autocorrectionDisabled(keyboard != .default)
                .focused($focused, equals: title)
                .accessibilityLabel(title)
                .padding(14)
                .frame(minHeight: 48)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 12))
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

    // Contact & links, About you, Skills & goal, Recommendations.
    // Recommendations is a choice, so it counts as complete either way.
    private var sectionDone: [Bool] {
        [
            viewModel.githubError == nil && viewModel.linkedInError == nil,
            !isBlank(viewModel.draftIntroduction) && !introTooLong
                && !isBlank(viewModel.draftInterests),
            !viewModel.draftSkills.isEmpty && viewModel.draftGoal != nil,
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
                focused = nil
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
            VStack(alignment: .leading, spacing: 8) {
                Text("Contact email").font(.subheadline.weight(.semibold))
                Text(viewModel.profile?.contactEmail ?? viewModel.account.email)
                    .textSelection(.enabled)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
            field("GitHub", prompt: "github.com/username",
                  text: $viewModel.draftGitHub, keyboard: .URL)
            if let error = viewModel.githubError { validation(error) }
            field("LinkedIn", prompt: "linkedin.com/in/username",
                  text: $viewModel.draftLinkedIn, keyboard: .URL)
            if let error = viewModel.linkedInError { validation(error) }
        }
    }
    
    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("About you")
            VStack(alignment: .leading, spacing: 8) {
                field("About me", prompt: "A short introduction in your own words",
                      text: $viewModel.draftIntroduction, multiline: true)
                Text("\(viewModel.draftIntroduction.count) / \(ProfileViewModel.introductionLimit) characters")
                    .font(.footnote)
                    .foregroundStyle(introTooLong ? UfuqTheme.destructive : UfuqTheme.secondaryText)
            }
            field("Interests (separated by commas)", prompt: "Mobile apps, Accessibility",
                  text: $viewModel.draftInterests)
        }
    }

    private func validation(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(UfuqTheme.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
    
    private var skillsSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Skills & goal")
            VStack(alignment: .leading, spacing: 8) {
                Text("Skills").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))],
                          alignment: .leading, spacing: 8) {
                    ForEach(SkillCluster.allCases, id: \.self) { skill in
                        skillChip(skill)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Development goal").font(.subheadline.weight(.semibold))
                Picker("Development goal", selection: $viewModel.draftGoal) {
                    Text("None").tag(SkillCluster?.none)
                    ForEach(SkillCluster.allCases, id: \.self) { skill in
                        Text(skill.editLabel).tag(SkillCluster?.some(skill))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(UfuqTheme.action)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(UfuqTheme.border) }
            }
        }
    }

    private func skillChip(_ skill: SkillCluster) -> some View {
        let selected = viewModel.draftSkills.contains(skill)
        return Button {
            if selected {
                viewModel.draftSkills.remove(skill)
            } else {
                viewModel.draftSkills.insert(skill)
            }
        } label: {
            HStack(spacing: 6) {
                Text(skill.editLabel)
                if selected { Image(systemName: "checkmark") }
            }
            .font(.subheadline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(selected ? UfuqTheme.onAction : UfuqTheme.ink)
            .background(selected ? UfuqTheme.action : UfuqTheme.surface, in: Capsule())
            .overlay { Capsule().stroke(UfuqTheme.border) }
        }
        .buttonStyle(.plain)
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }
}

private extension SkillCluster {
    var editLabel: String {
        switch self {
        case .communication: "Communication"
        case .teamwork: "Teamwork"
        case .problemSolving: "Problem solving"
        case .planningAndOrganization: "Planning & organisation"
        case .learning: "Learning"
        case .initiativeAndEnterprise: "Initiative & enterprise"
        case .selfManagement: "Self-management"
        case .technology: "Technology"
        }
    }
}
