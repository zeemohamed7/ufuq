import SwiftUI
import UfuqModels

struct SkillsView: View {
    let viewModel: ProfileViewModel

    var body: some View {
        WorkspacePage(title: "Skills") {
            if let profile = viewModel.profile {
                UfuqCard {
                    Text("Your skill areas").font(.headline)
                    Text("Skills you add yourself are self-reported and are not verified evidence.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                UfuqCard {
                    ForEach(SkillCluster.allCases, id: \.self) { skill in
                        row(skill,
                            selected: profile.skills.contains(skill),
                            isGoal: profile.developmentGoal == skill)
                    }
                }
                NavigationLink {
                    EditProfileView(viewModel: viewModel)
                } label: {
                    Text("Edit skills")
                }
                .buttonStyle(WorkspaceActionStyle(primary: true))
            } else {
                UfuqCard {
                    Label("Profile not set up yet", systemImage: "person.crop.circle.badge.questionmark")
                        .font(.headline)
                    Text("Your student profile has not been created yet.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
    }

    private func row(_ skill: SkillCluster, selected: Bool, isGoal: Bool) -> some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? UfuqTheme.action : UfuqTheme.secondaryText)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(skill.displayName).font(.subheadline.weight(.medium))
            Spacer(minLength: UfuqTheme.compactSpacing)
            if isGoal {
                Text("Growth area")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(UfuqTheme.accent.opacity(0.18), in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }
}
