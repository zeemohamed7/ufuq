import SwiftUI
import UfuqModels

struct SupervisorSkillSelection: View {
    // nil means No. An empty set means Yes with no skills chosen yet.
    @Binding var selection: Set<SkillCluster>?
    let guidance: String

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Did the student demonstrate any skills?")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Picker("Skills demonstrated", selection: Binding(
                get: { selection != nil },
                set: { selection = $0 ? (selection ?? []) : nil }
            )) {
                Text("No").tag(false)
                Text("Yes").tag(true)
            }
            .pickerStyle(.segmented)
            if let skills = Binding($selection) {
                Text(guidance).font(.subheadline).foregroundStyle(.secondary)
                SupervisorSkillPicker(selectedSkills: skills)
            }
        }
    }
}

private struct SupervisorSkillPicker: View {
    @Binding var selectedSkills: Set<SkillCluster>

    var body: some View {
        VStack(spacing: 0) {
            ForEach(SkillCluster.allCases, id: \.self) { skill in
                let selected = selectedSkills.contains(skill)
                Button {
                    if selected { selectedSkills.remove(skill) } else { selectedSkills.insert(skill) }
                } label: {
                    HStack {
                        Text(skill.horizonTitle).font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? UfuqTheme.action : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
