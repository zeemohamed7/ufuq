import SwiftUI

/// Centered "Choose programme area" popup from the Figma frames
/// (ProgrammeSelectionExplore_Light/Dark). Present it with `.fullScreenCover`
/// and `.presentationBackground(.clear)` so the dimmed backdrop shows Explore behind it.
/// `selectedProgramme` uses "All" for no filter, matching `DiscoveryView`.
struct ProgrammePickerSheet: View {
    @Binding var selectedProgramme: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private struct ProgrammeOption: Identifiable {
        let title: String   // text shown to the user
        let value: String   // value stored in `selectedProgramme`
        var id: String { value }
    }

    private let options: [ProgrammeOption] = [
        ProgrammeOption(title: "All programmes", value: "All"),
        ProgrammeOption(title: "ICT", value: "ICT"),
        ProgrammeOption(title: "Engineering", value: "Engineering"),
        ProgrammeOption(title: "Business", value: "Business"),
        ProgrammeOption(title: "Logistics", value: "Logistics"),
        ProgrammeOption(title: "Creative Media", value: "Creative Media")
    ]

    // Figma: light card with white rows, dark card with darker rows.
    private var cardBackground: Color {
        colorScheme == .dark ? UfuqTheme.surface : UfuqTheme.background
    }
    private var rowBackground: Color {
        colorScheme == .dark ? UfuqTheme.background : UfuqTheme.surface
    }

    var body: some View {
        ZStack {
            // Dimmed backdrop: tap outside the card to close.
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .opacity(appeared ? 1 : 0)
                .onTapGesture { close() }
                .accessibilityHidden(true)

            card
                .opacity(appeared ? 1 : 0)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.97)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                appeared = true
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Choose programme area")
                .font(.headline)
                .foregroundStyle(UfuqTheme.ink)
                .accessibilityAddTraits(.isHeader)

            ScrollView {
                VStack(spacing: UfuqTheme.compactSpacing) {
                    ForEach(options) { option in
                        row(for: option)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(UfuqTheme.contentSpacing + UfuqTheme.compactSpacing)
        .frame(maxWidth: 340)
        .fixedSize(horizontal: false, vertical: true)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
        .padding(UfuqTheme.spacing)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
    }

    private func row(for option: ProgrammeOption) -> some View {
        let isSelected = selectedProgramme == option.value

        return Button {
            selectedProgramme = option.value
            close()
        } label: {
            HStack {
                Text(option.title)
                    .font(.body)
                    .foregroundStyle(isSelected ? UfuqTheme.action : UfuqTheme.ink)

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(
                rowBackground,
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(isSelected ? UfuqTheme.action : UfuqTheme.border, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Dismiss without the system slide-up so only the fade/scale plays.
    private func close() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { dismiss() }
    }
}

#Preview("Light") {
    @Previewable @State var programme = "All"
    return ProgrammePickerSheet(selectedProgramme: $programme)
        .background(UfuqAtmosphereBackground())
}

#Preview("Dark") {
    @Previewable @State var programme = "ICT"
    return ProgrammePickerSheet(selectedProgramme: $programme)
        .background(UfuqAtmosphereBackground())
        .preferredColorScheme(.dark)
}
