import SwiftUI

struct AppearancePickerSheet: View {
    @AppStorage(AppearancePreference.storageKey)
    private var rawValue = AppearancePreference.defaultValue.rawValue
    @Environment(\.dismiss) private var dismiss

    private var selected: AppearancePreference {
        AppearancePreference(rawValue: rawValue) ?? .defaultValue
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance") {
                    ForEach(AppearancePreference.allCases) { option in
                        Button {
                            rawValue = option.rawValue
                        } label: {
                            HStack {
                                Text(option.title).foregroundStyle(UfuqTheme.ink)
                                Spacer()
                                if selected == option {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(UfuqTheme.action)
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityValue(selected == option ? "Selected" : "Not selected")
                    }
                    .listRowBackground(Color.clear.ufuqGlass(radius: UfuqTheme.controlRadius))
                }
                Section {
                    Text("Applies to the whole app on this device. System follows your iPhone setting.")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        .listRowBackground(Color.clear.ufuqGlass(radius: UfuqTheme.controlRadius))
                }
            }
            .scrollContentBackground(.hidden)
            .background { WorkspaceBackground() }
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(selected.colorScheme)
    }
}
