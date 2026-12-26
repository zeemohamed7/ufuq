import SwiftUI
import UfuqModels

/// Only displays trusted project-scoped names; never fetches other users' private accounts.
struct ProjectSupervisorsView: View {
    let project: Project

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if project.supervisorIDs.isEmpty {
                Text("Supervisor access pending").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            } else {
                ForEach(Array(Set(project.supervisorIDs)).sorted(), id: \.self) { uid in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.supervisorDisplayName(for: uid) ?? "Assigned supervisor")
                            .font(.subheadline.weight(.semibold))
                        Text("Supervisor").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
}
