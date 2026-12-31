import SwiftUI
import UfuqModels

struct AcademicFormSheet<Content: View, Footer: View>: View {
    let title: String
    let busy: Bool
    var closeLabel = "Cancel"
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WorkspaceForm {
                content().disabled(busy)
            }
            .workspaceScreenTitle(title, presentation: .pushed)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(closeLabel) { dismiss() }.disabled(busy)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footer()
                    .padding(.horizontal, UfuqTheme.spacing)
                    .padding(.vertical, UfuqTheme.contentSpacing)
                    .background(UfuqTheme.background)
                    .overlay(alignment: .top) { Divider() }
            }
        }
        .tint(UfuqTheme.action)
        .interactiveDismissDisabled(busy)
        .presentationDragIndicator(.visible)
    }
}

struct AcademicMenuField: View {
    let title: String
    let icon: String
    let placeholder: String
    let value: String?
    @Binding var selection: String?
    let options: [(id: String, title: String)]
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.subheadline.bold())
            Menu {
                Picker(title, selection: $selection) {
                    Text(placeholder).tag(String?.none)
                    ForEach(options, id: \.id) { option in
                        Text(option.title).tag(Optional(option.id))
                    }
                }
            } label: {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: icon).foregroundStyle(UfuqTheme.action)
                    Text(value ?? placeholder)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(UfuqTheme.ink.opacity(value == nil ? 0.7 : 1))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(minHeight: 48)
                .glassControl(selected: value != nil)
                .contentShape(Rectangle())
            }
            .opacity(enabled ? 1 : 0.55)
            .accessibilityLabel(title)
            .accessibilityValue(value ?? placeholder)
        }
    }
}

struct AcademicProgrammeField: View {
    let programmes: [Programme]
    @Binding var selection: String?

    var body: some View {
        if let programme = programmes.first, programmes.count == 1 {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Programme").font(.subheadline.bold())
                Text(programme.name).foregroundStyle(UfuqTheme.secondaryText)
            }
            .task(id: programme.id) { selection = programme.id }
        } else {
            AcademicMenuField(title: "Programme", icon: "graduationcap", placeholder: "Select a programme",
                              value: programmes.first { $0.id == selection }?.name, selection: $selection,
                              options: programmes.map { ($0.id, $0.name) })
        }
    }
}
