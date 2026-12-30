import SwiftUI

struct AppearancePickerSheet: View {
    @AppStorage(AppearancePreference.storageKey)
    private var rawValue = AppearancePreference.defaultValue.rawValue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private var selected: AppearancePreference {
        AppearancePreference(rawValue: rawValue) ?? .defaultValue
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 0) {
                        ForEach(AppearancePreference.allCases) { option in
                            Button {
                                rawValue = option.rawValue
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: symbol(for: option))
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(UfuqTheme.action)
                                        .frame(width: 28)
                                        .accessibilityHidden(true)
                                    Text(option.title).font(.body.weight(.medium))
                                        .foregroundStyle(UfuqTheme.ink)
                                    Spacer(minLength: 12)
                                    Image(systemName: selected == option ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selected == option ? UfuqTheme.action : UfuqTheme.secondaryText)
                                        .accessibilityHidden(true)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .frame(minHeight: 56)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityValue(selected == option ? "Selected" : "Not selected")
                            .accessibilityAddTraits(selected == option ? .isSelected : [])
                            if option != AppearancePreference.allCases.last {
                                Divider().padding(.leading, 56).padding(.trailing, 16)
                            }
                        }
                    }
                    .ufuqGlass(radius: 20)
                    Text("Applies across Ufuq on this device. System follows your iPhone setting.")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                .padding(20)
                .frame(maxWidth: 650, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background { WorkspaceBackground().ignoresSafeArea() }
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(selected.colorScheme)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func symbol(for option: AppearancePreference) -> String {
        switch option {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }
}
