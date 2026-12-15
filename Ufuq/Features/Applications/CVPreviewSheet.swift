import PDFKit
import SwiftUI
import UfuqModels

struct CVPreviewSource: Identifiable {
    let document: DocumentReference
    var id: String { document.storagePath }
    var fileName: String { document.fileName }
}

struct CVPreviewSheet: View {
    let source: CVPreviewSource
    let uid: String
    @Environment(\.dismiss) private var dismiss
    @State private var document: PDFDocument?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(source.fileName).font(.subheadline).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, UfuqTheme.spacing)
                    .padding(.vertical, UfuqTheme.contentSpacing)
                if let document {
                    CVPDFView(document: document)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    ContentUnavailableView {
                        Label("Unable to Preview CV", systemImage: "doc.text")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Retry") { Task { await load() } }
                            .buttonStyle(.bordered).frame(minHeight: 44)
                    }
                } else {
                    ProgressView("Loading CV…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(UfuqTheme.background)
            .navigationTitle("CV Preview").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.frame(minHeight: 44)
                }
            }
        }
        .tint(UfuqTheme.action)
        .task(id: source.id) { await load() }
    }

    @MainActor
    private func load() async {
        document = nil
        errorMessage = nil
        do {
            let file = try await FirebaseCVService().download(source.document, uid: uid)
            try Task.checkCancellation()
            guard let pdf = PDFDocument(data: file.data), pdf.pageCount > 0 else {
                throw CVFile.ValidationError.invalidPDF
            }
            document = pdf
        } catch is CancellationError {
            // Dismissing the sheet ends preview presentation without surfacing an error.
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct CVPDFView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        // Preserve the reader's scroll position and zoom during unrelated SwiftUI updates.
        guard view.document !== document else { return }
        view.document = document
        view.autoScales = true
    }
}
