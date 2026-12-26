import SwiftUI
import UfuqModels

struct PrivateApplicationNoteView: View {
    @State private var store: PrivateApplicationNoteViewModel
    @State private var confirmingReload = false
    @State private var expanded = false

    init(applicationID: String, reviewerID: String) {
        _store = State(initialValue: PrivateApplicationNoteViewModel(applicationID: applicationID, reviewerID: reviewerID))
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                TextField("Add a note", text: $store.text, axis: .vertical)
                    .lineLimit(4...8).font(.subheadline)
                    .padding(UfuqTheme.contentSpacing)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .accessibilityLabel("Private reviewer note")
                    .disabled(!store.loaded || store.loading || store.saving)
                if store.text.count > ApplicationReview.maximumNoteLength {
                    Text("Keep the note within 5,000 characters.").font(.footnote).foregroundStyle(UfuqTheme.destructive)
                }
                if let error = store.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle").font(.footnote)
                    Button("Reload saved note") {
                        if store.hasChanges { confirmingReload = true }
                        else { Task { await store.load() } }
                    }
                    .buttonStyle(DirectoryGlassButtonStyle())
                    .disabled(store.loading || store.saving)
                }
                if store.hasChanges || store.saving {
                    Button(store.saving ? "Saving…" : "Save note") { Task { await store.save() } }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                        .disabled(!store.canSave)
                }
            }
            .padding(.top, UfuqTheme.compactSpacing)
        } label: {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Image(systemName: "lock")
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 32, height: 32)
                    .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text("Private note").foregroundStyle(UfuqTheme.ink)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 56, alignment: .leading)
        }
        .tint(UfuqTheme.action)
        .task { await store.load() }
        .alert("Discard unsaved note changes?", isPresented: $confirmingReload) {
            Button("Reload", role: .destructive) { Task { await store.load() } }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Reloading replaces your unsaved note with the saved version.") }
    }
}
