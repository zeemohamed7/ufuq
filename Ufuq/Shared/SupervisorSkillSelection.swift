import SwiftUI
import UfuqModels

struct SupervisorSkillSelection: View {
    // nil means No. An empty set means Yes with no skills chosen yet.
    @Binding var selection: Set<SkillCluster>?
    let guidance: String

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Verify demonstrated skills?")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Picker("Skills demonstrated", selection: Binding(
                get: { selection != nil },
                set: { selection = $0 ? (selection ?? []) : nil }
            )) {
                Text("No").tag(false)
                Text("Yes").tag(true)
            }
            .pickerStyle(.segmented)
            if selection != nil {
                Text(guidance).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                SupervisorSkillPicker(selectedSkills: Binding(
                    // SwiftUI may read the departing grid after No clears the optional.
                    get: { selection ?? [] },
                    set: { skills in
                        // An update from a departing grid must not turn No back into Yes.
                        guard selection != nil else { return }
                        selection = skills
                    }
                ))
            }
        }
    }
}

private struct SupervisorSkillPicker: View {
    @Binding var selectedSkills: Set<SkillCluster>
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
              count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(SkillCluster.allCases, id: \.self) { skill in
                let selected = selectedSkills.contains(skill)
                Button {
                    if selected { selectedSkills.remove(skill) } else { selectedSkills.insert(skill) }
                } label: {
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                            .font(.subheadline)
                            .foregroundStyle(selected ? UfuqTheme.action : UfuqTheme.secondaryText)
                            .accessibilityHidden(true)
                        Text(skill.horizonTitle).font(.caption.weight(.medium))
                            .foregroundStyle(selected ? UfuqTheme.action : UfuqTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .leading)
                    .background(selected ? UfuqTheme.action.opacity(0.12) : UfuqTheme.ink.opacity(0.025),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(selected ? UfuqTheme.action.opacity(0.6) : UfuqTheme.border)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
