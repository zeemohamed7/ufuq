import SwiftUI
import UfuqModels

struct PlacementOfferTermsView: View {
    let offer: PlacementOffer

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Offer Terms").font(.headline).accessibilityAddTraits(.isHeader)
            Text(offer.terms)
            Label("Respond by \(offer.responseDeadline.formatted(date: .abbreviated, time: .shortened))",
                  systemImage: "calendar")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
        }
    }
}

struct PlacementOfferComposer: View {
    @Environment(\.dismiss) private var dismiss
    @State private var terms = ""
    @FocusState private var editingTerms: Bool
    @State private var deadline = Date().addingTimeInterval(7 * 24 * 60 * 60)
    @State private var reviewing = false
    @State private var sending = false
    @State private var errorMessage: String?
    let send: (PlacementOffer) async throws -> Void
    let onSent: () -> Void

    private var offer: PlacementOffer { PlacementOffer(terms: terms, responseDeadline: deadline) }

    var body: some View {
        NavigationStack {
            WorkspacePage(title: reviewing ? "Review Offer" : "Draft Offer") {
                if reviewing {
                    PlacementOfferTermsView(offer: offer)
                    Button(sending ? "Sending…" : "Send offer") { sendOffer() }
                        .buttonStyle(WorkspaceActionStyle(primary: true))
                        .disabled(sending || !offer.isValid(at: Date()))
                } else {
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        Text("Offer Terms").font(.headline)
                        TextField("Describe the placement terms", text: $terms, axis: .vertical)
                            .lineLimit(4...10)
                            .focused($editingTerms)
                            .padding(UfuqTheme.contentSpacing)
                            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                            .accessibilityLabel("Offer terms")
                        if offer.terms.isEmpty {
                            Text("Enter the placement terms to review the offer.")
                                .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        } else if offer.terms.unicodeScalars.count > PlacementOffer.maximumTermsLength {
                            Text("Keep the terms within 5,000 characters.")
                                .font(.footnote).foregroundStyle(UfuqTheme.destructive)
                        }
                    }
                    DatePicker("Response deadline", selection: $deadline, in: Date()...)
                    Button("Review offer") { reviewing = true }
                        .buttonStyle(WorkspaceActionStyle(primary: true))
                        .disabled(!offer.isValid(at: Date()))
                }
                if deadline <= .now {
                    Text("Choose a future response deadline.").foregroundStyle(UfuqTheme.destructive)
                }
                if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(UfuqTheme.destructive) }
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editingTerms = false }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(sending)
                }
                if reviewing {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            reviewing = false
                        } label: {
                            Label("Edit offer", systemImage: "pencil").labelStyle(.iconOnly)
                        }
                        .accessibilityLabel("Edit offer")
                        .disabled(sending)
                    }
                }
            }
        }
        .interactiveDismissDisabled(sending)
    }

    private func sendOffer() {
        let reviewedOffer = offer
        guard !sending, reviewedOffer.isValid(at: Date()) else { return }
        sending = true
        errorMessage = nil
        Task {
            defer { sending = false }
            do {
                try await send(reviewedOffer)
                dismiss()
                onSent()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
