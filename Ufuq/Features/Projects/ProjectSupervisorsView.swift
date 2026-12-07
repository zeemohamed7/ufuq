import SwiftUI
import UfuqModels

/// Only displays trusted project-scoped names; never fetches other users' private accounts.
struct ProjectSupervisorsView: View {
    let project: Project

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if project.supervisorIDs.isEmpty {
                Text("No supervisor assigned yet").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(Array(Set(project.supervisorIDs)).sorted(), id: \.self) { uid in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.supervisorDisplayName(for: uid) ?? "Assigned supervisor")
                            .font(.subheadline.weight(.semibold))
                        Text("Supervisor").font(.caption).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
}
