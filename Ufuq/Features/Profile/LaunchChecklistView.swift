import SwiftUI
import UfuqModels

struct LaunchChecklistView: View {
    let viewModel: ProfileViewModel

    private struct ChecklistItem: Identifiable {
        let id: String
        let title: String
        let detail: String
        let done: Bool
    }

    private var items: [ChecklistItem] {
        guard let profile = viewModel.profile else { return [] }
        let introduction = profile.introduction.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            ChecklistItem(id: "email", title: "Contact email",
                          detail: "So people can reach you about your applications.",
                          done: profile.contactEmail.contains("@")),
            ChecklistItem(id: "about", title: "About me",
                          detail: "A short introduction in your own words.",
                          done: !introduction.isEmpty),
            ChecklistItem(id: "interests", title: "Interests",
                          detail: "Topics you want to work on.",
                          done: !profile.interests.isEmpty),
            ChecklistItem(id: "skills", title: "Skills",
                          detail: "Skill areas you can show evidence for.",
                          done: !profile.skills.isEmpty),
            ChecklistItem(id: "goal", title: "Development goal",
                          detail: "The skill area you want to grow.",
                          done: profile.developmentGoal != nil),
            ChecklistItem(id: "cv", title: "CV uploaded",
                          detail: "Many opportunities require a CV.",
                          done: profile.cv != nil),
            ChecklistItem(id: "consent", title: "Recommendations on",
                          detail: "Lets Ufuq suggest opportunities from your profile.",
                          done: profile.recommendationConsent)
        ]
    }

    var body: some View {
        WorkspacePage(title: "Launch checklist") {
            if viewModel.profile == nil {
                UfuqCard {
                    Label("Profile not set up yet", systemImage: "person.crop.circle.badge.questionmark")
                        .font(.headline)
                    Text("Your student profile has not been created yet.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                summaryCard
                itemsCard
                actions
            }
        }
    }

    private var doneCount: Int { items.filter(\.done).count }

    private var summaryCard: some View {
        UfuqCard {
            Text("Review your profile before your next application")
                .font(.headline)
            Text("\(doneCount) of \(items.count) ready")
                .font(.subheadline).foregroundStyle(.secondary)
            ProgressView(value: Double(doneCount), total: Double(max(items.count, 1)))
                .tint(UfuqTheme.action)
        }
    }

    private var itemsCard: some View {
        UfuqCard {
            ForEach(items) { item in
                HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(item.done ? UfuqTheme.action : Color.secondary)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.subheadline.weight(.medium))
                        Text(item.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityValue(item.done ? "Done" : "Not done")
            }
        }
    }

    private var actions: some View {
        VStack(spacing: UfuqTheme.compactSpacing) {
            NavigationLink {
                EditProfileView(viewModel: viewModel)
            } label: {
                Text("Edit profile")
            }
            .buttonStyle(WorkspaceActionStyle())
            if viewModel.profile?.cv == nil {
                NavigationLink {
                    CVDocumentView(viewModel: viewModel)
                } label: {
                    Text("Upload CV")
                }
                .buttonStyle(WorkspaceActionStyle())
            }
        }
    }
}
