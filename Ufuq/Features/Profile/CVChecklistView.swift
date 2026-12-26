import SwiftUI
import UfuqModels

struct CVChecklistView: View {
    let viewModel: ProfileViewModel
    @AppStorage private var checkedItems: String
    @AppStorage private var reviewedDocument: String
    @AppStorage private var cvReviewed: Bool

    init(viewModel: ProfileViewModel) {
        self.viewModel = viewModel
        let uid = viewModel.account.id
        _checkedItems = AppStorage(wrappedValue: "", "cvPreparationChecks.\(uid)")
        _reviewedDocument = AppStorage(wrappedValue: "", "cvPreparationDocument.\(uid)")
        _cvReviewed = AppStorage(wrappedValue: false, "cvReviewed.\(uid)")
    }

    private var checkedSteps: Set<CVPreparationStep> {
        Set(checkedItems.split(separator: "|").compactMap { CVPreparationStep(rawValue: String($0)) })
    }

    private var documentKey: String {
        guard let cv = viewModel.profile?.cv else { return "" }
        return "\(cv.id)|\(cv.storagePath)"
    }

    private var maximumMiB: Int { CVFile.maximumByteCount / (1024 * 1024) }

    var body: some View {
        WorkspacePage(title: "CV & preparation") {
            NavigationLink {
                CVDocumentView(viewModel: viewModel)
            } label: {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: "doc.text")
                        .font(.title3).foregroundStyle(UfuqTheme.action)
                        .frame(width: 36, height: 36)
                        .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("My CV").font(.subheadline.weight(.semibold))
                        Text(viewModel.profile?.cv?.fileName ?? "Upload your CV")
                            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.secondaryText)
                        .accessibilityHidden(true)
                }
                .padding(UfuqTheme.contentSpacing)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .ufuqGlass(radius: 16, interactive: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            WorkspaceSection(title: "What the app accepts") {
                UfuqGlassCard {
                    point("PDF format only", symbol: "checkmark.circle")
                    point("Up to \(maximumMiB) MiB", symbol: "checkmark.circle")
                    point("The file must open as a readable PDF", symbol: "checkmark.circle")
                    point("File name of 255 characters or fewer", symbol: "checkmark.circle")
                }
            }
            WorkspaceSection(title: "CV preparation checklist") {
                UfuqGlassCard {
                    ForEach(CVPreparationStep.allCases, id: \.self) { step in
                        Button {
                            var checked = checkedSteps
                            if checked.contains(step) { checked.remove(step) } else { checked.insert(step) }
                            checkedItems = checked.map(\.rawValue).sorted().joined(separator: "|")
                            updateReadiness()
                        } label: {
                            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                                Image(systemName: checkedSteps.contains(step) ? "checkmark.square.fill" : "square")
                                    .font(.title3).foregroundStyle(UfuqTheme.action)
                                    .accessibilityHidden(true)
                                Text(step.title).font(.subheadline).multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(step.title)
                        .accessibilityValue(checkedSteps.contains(step) ? "Checked" : "Not checked")
                        .accessibilityAddTraits(checkedSteps.contains(step) ? .isSelected : [])
                    }
                }
            }

        }
        .onAppear { resetForCurrentCV() }
        .onChange(of: documentKey) { _, _ in resetForCurrentCV() }
    }

    private func resetForCurrentCV() {
        if reviewedDocument != documentKey {
            if !reviewedDocument.isEmpty { checkedItems = "" }
            reviewedDocument = documentKey
        }
        updateReadiness()
    }

    private func updateReadiness() {
        cvReviewed = CVPreparationStep.isComplete(checkedSteps, hasCV: viewModel.profile?.cv != nil)
    }

    private func point(_ text: String, symbol: String = "circle") -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
            .foregroundStyle(UfuqTheme.ink)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}
