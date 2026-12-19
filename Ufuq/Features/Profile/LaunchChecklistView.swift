import SwiftUI
import UfuqModels

struct LaunchChecklistView: View {
    let viewModel: ProfileViewModel
    @AppStorage private var cvReviewed: Bool

    init(viewModel: ProfileViewModel) {
        self.viewModel = viewModel
        _cvReviewed = AppStorage(wrappedValue: false, "cvReviewed.\(viewModel.account.id)")
    }
    
    private var checklist: LaunchChecklist? {
        guard let profile = viewModel.profile else { return nil }
        return LaunchChecklist(profile: profile, cvReviewed: cvReviewed)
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
                stepsList
                actions
            }
        }
    }

    private var summaryCard: some View {
        UfuqCard {
            Text("\(checklist?.readyCount ?? 0) of \(checklist?.steps.count ?? 4) ready")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(UfuqTheme.action)
            Text(summaryText)
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(checklist?.steps ?? []) { step in
                    Capsule()
                        .fill(step.isReady ? UfuqTheme.action : UfuqTheme.border)
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var summaryText: String {
        switch checklist?.next {
        case .profile: "Add your contact email and a short introduction."
        case .skillsAndInterests: "Choose your skills and interests so Ufuq can suggest opportunities."
        case .cv: "Upload your CV so you can apply."
        case .cvReview: "Your profile, skills and CV are in place. Review your CV before your next application."
        case nil: "You're ready to apply."
        }
    }

    private var stepsList: some View {
        VStack(spacing: UfuqTheme.contentSpacing) {
            if let checklist, let profile = viewModel.profile {
                ForEach(Array(checklist.steps.enumerated()), id: \.element.id) { index, step in
                    stepCard(number: index + 1, step: step,
                             isNext: checklist.next == step.kind, profile: profile)
                }
            }
        }
    }

    private func stepCard(number: Int, step: LaunchStep, isNext: Bool,
                          profile: StudentProfile) -> some View {
        UfuqCard {
            HStack {
                Text(String(format: "%02d", number))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                Spacer()
                if step.isReady {
                    Text("Ready").font(.footnote.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                } else if isNext {
                    Text("Next step").font(.footnote.weight(.semibold))
                        .foregroundStyle(UfuqTheme.gold)
                }
            }
            Text(stepTitle(step.kind)).font(.title3.weight(.semibold))
            Text(stepDetail(step.kind, profile: profile))
                .font(.subheadline).foregroundStyle(.secondary)
            if step.kind == .cvReview, profile.cv != nil {
                NavigationLink {
                    CVChecklistView(viewModel: viewModel)
                        .onAppear { cvReviewed = true }
                } label: {
                    Text("Review now →")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func stepTitle(_ kind: LaunchStepKind) -> String {
        switch kind {
        case .profile: "Complete your profile"
        case .skillsAndInterests: "Add skills & interests"
        case .cv: "Upload your CV"
        case .cvReview: "Review CV readiness"
        }
    }

    private func stepDetail(_ kind: LaunchStepKind, profile: StudentProfile) -> String {
        switch kind {
        case .profile:
            return "\(viewModel.account.displayName) · \(profile.programme)"
        case .skillsAndInterests:
            let parts = profile.skills.map(\.displayName) + profile.interests
            return parts.isEmpty ? "Choose your skill areas and interests"
                                 : parts.prefix(3).joined(separator: " · ")
        case .cv:
            guard let cv = profile.cv else { return "Many opportunities require a CV." }
            let size = ByteCountFormatter.string(fromByteCount: Int64(cv.byteCount), countStyle: .file)
            return "\(cv.fileName) · PDF · \(size)"
        case .cvReview:
            return "Check structure and role-specific evidence"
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
