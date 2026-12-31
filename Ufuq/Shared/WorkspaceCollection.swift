import SwiftUI

/// Keep each card as a native row. Borderless controls act independently when
/// one row contains multiple actions, such as opening and withdrawing an application.
struct WorkspaceList<Content: View>: View {
    let title: String
    var presentation: WorkspacePresentation = .pushed
    var spacing: CGFloat = UfuqTheme.spacing
    @ViewBuilder var content: Content

    var body: some View {
        List {
            content
                .workspaceRow()
                .navigationLinkIndicatorVisibility(.hidden)
        }
        .listStyle(.plain)
        .listSectionSpacing(.custom(spacing))
        .workspaceCollection(spacing: spacing)
        .workspaceScreenTitle(title, presentation: presentation)
    }
}

struct WorkspaceForm<Content: View>: View {
    var spacing: CGFloat = UfuqTheme.spacing
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            // Keep glass borders and heading accents inside the grouped row mask.
            content.workspaceRow(horizontalInset: WorkspaceStyle.inset)
        }
        .formStyle(.grouped)
        .listSectionSpacing(.custom(spacing))
        .workspaceCollection(spacing: spacing, margin: 0)
    }
}

private extension View {
    func workspaceRow(horizontalInset: CGFloat = 0) -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: horizontalInset, bottom: 0, trailing: horizontalInset))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    func workspaceCollection(spacing: CGFloat, margin: CGFloat = WorkspaceStyle.inset) -> some View {
        self
            .buttonStyle(.borderless)
            .listRowSpacing(spacing)
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .contentMargins(.vertical, 16, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
            .foregroundStyle(UfuqTheme.ink)
            .background { WorkspaceBackground() }
    }
}

/// Preserve the system Back button until leaving would lose edits.
private struct FormExitProtection: ViewModifier {
    let changed: Bool
    let saving: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(changed || saving)
            .toolbar {
                if changed || saving {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.backward") { confirming = true }
                            .labelStyle(.iconOnly)
                            .disabled(saving)
                    }
                }
            }
            .alert("Discard unsaved changes?", isPresented: $confirming) {
                Button("Keep editing", role: .cancel) {}
                Button("Discard changes", role: .destructive) { dismiss() }
            }
    }
}

extension View {
    func protectFormEdits(_ changed: Bool, saving: Bool) -> some View {
        modifier(FormExitProtection(changed: changed, saving: saving))
    }

    func formKeyboardDone(_ done: @escaping () -> Void) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done", action: done)
            }
        }
    }
}
