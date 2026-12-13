import SwiftUI
import UfuqModels

struct EditProfileView: View {
    @Bindable var viewModel: ProfileViewModel
    @Environment(\.dismiss) private var dismiss

    private var introTooLong: Bool {
        viewModel.draftIntroduction.count > ProfileViewModel.introductionLimit
    }

    var body: some View {
        WorkspacePage(title: "Edit profile") {
            academicCard
            contactCard
            linksCard
            aboutCard
            interestsCard
            skillsCard
            goalCard
            consentCard
            if let error = viewModel.saveError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(UfuqTheme.destructive)
            }
            Button {
                Task {
                    if await viewModel.save() { dismiss() }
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
        .onAppear { viewModel.startEditing() }
    }

    // Read-only: students cannot change these (Figma + firestore.rules).
    private var academicCard: some View {
        UfuqCard {
            Text("Student ID").font(.caption).foregroundStyle(.secondary)
            Text(viewModel.profile?.studentNumber ?? "—")
            Text("Programme").font(.caption).foregroundStyle(.secondary)
            Text(viewModel.profile?.programme ?? "—")
            Text("These details can't be changed here.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var contactCard: some View {
        UfuqCard {
            Text("Contact email").font(.caption).foregroundStyle(.secondary)
            TextField("you@example.com", text: $viewModel.draftEmail)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }
    
    private var linksCard: some View {
        UfuqCard {
            Text("GitHub").font(.caption).foregroundStyle(.secondary)
            TextField("github.com/username", text: $viewModel.draftGitHub)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if let error = viewModel.githubError {
                Text(error).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
            Text("LinkedIn").font(.caption).foregroundStyle(.secondary)
            TextField("linkedin.com/in/username", text: $viewModel.draftLinkedIn)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if let error = viewModel.linkedInError {
                Text(error).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
        }
    }

    private var aboutCard: some View {
        UfuqCard {
            Text("About me").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $viewModel.draftIntroduction)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 110)
            Text("\(viewModel.draftIntroduction.count) / \(ProfileViewModel.introductionLimit) characters")
                .font(.footnote)
                .foregroundStyle(introTooLong ? UfuqTheme.destructive : Color.secondary)
        }
    }

    private var interestsCard: some View {
        UfuqCard {
            Text("Interests").font(.caption).foregroundStyle(.secondary)
            TextField("Mobile apps, Accessibility", text: $viewModel.draftInterests)
            Text("Separate interests with commas.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var skillsCard: some View {
        UfuqCard {
            Text("Skills").font(.caption).foregroundStyle(.secondary)
            ForEach(SkillCluster.allCases, id: \.self) { skill in
                Button {
                    if viewModel.draftSkills.contains(skill) {
                        viewModel.draftSkills.remove(skill)
                    } else {
                        viewModel.draftSkills.insert(skill)
                    }
                } label: {
                    HStack {
                        Text(skill.editLabel).font(.subheadline)
                        Spacer()
                        if viewModel.draftSkills.contains(skill) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(UfuqTheme.action)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(viewModel.draftSkills.contains(skill) ? "Selected" : "Not selected")
            }
        }
    }

    private var goalCard: some View {
        UfuqCard {
            Text("Development goal").font(.caption).foregroundStyle(.secondary)
            Picker("Development goal", selection: $viewModel.draftGoal) {
                Text("None").tag(SkillCluster?.none)
                ForEach(SkillCluster.allCases, id: \.self) { skill in
                    Text(skill.editLabel).tag(SkillCluster?.some(skill))
                }
            }
            .pickerStyle(.menu)
            .tint(UfuqTheme.action)
        }
    }

    private var consentCard: some View {
        UfuqCard {
            Toggle("Use my profile for recommendations", isOn: $viewModel.draftConsent)
                .tint(UfuqTheme.action)
        }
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
