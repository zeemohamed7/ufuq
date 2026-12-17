import SwiftUI
import UfuqModels

struct PrivateApplicationNoteView: View {
    @State private var store: PrivateApplicationNoteViewModel
    @State private var confirmingReload = false
    @State private var expanded = false

    init(applicationID: String, reviewerID: String) {
        _store = State(initialValue: PrivateApplicationNoteViewModel(applicationID: applicationID, reviewerID: reviewerID))
    }

    private var buttonTitle: String {
        if store.loading { return "Loading…" }
        if store.saving { return "Saving…" }
        return store.loaded && store.record != nil && !store.hasChanges ? "Saved" : "Save note"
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
                    }.frame(minHeight: 44).disabled(store.loading || store.saving)
                }
                Button(buttonTitle) { Task { await store.save() } }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .disabled(!store.canSave)
            }
            .padding(.top, UfuqTheme.compactSpacing)
        } label: {
            Label("Private Reviewer Note", systemImage: "lock")
                .font(.headline)
                .foregroundStyle(UfuqTheme.ink)
                .frame(minHeight: 44, alignment: .leading)
        }
        .tint(UfuqTheme.action)
        .task { await store.load() }
        .alert("Discard unsaved note changes?", isPresented: $confirmingReload) {
            Button("Reload", role: .destructive) { Task { await store.load() } }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Reloading replaces your unsaved note with the saved version.") }
    }
}
