import PDFKit
import SwiftUI
import UfuqModels

struct CVPreviewSource: Identifiable {
    let document: DocumentReference
    var id: String { document.storagePath }
    var fileName: String { document.fileName }
}

struct CVAttachmentRow: View {
    let fileName: String
    let onPreview: () -> Void

    var body: some View {
        Button(action: onPreview) {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Image(systemName: "doc.text")
                    .font(.title3).foregroundStyle(UfuqTheme.action)
                    .frame(width: 36, height: 40)
                    .background(UfuqTheme.action.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(fileName).multilineTextAlignment(.leading)
                Spacer(minLength: UfuqTheme.compactSpacing)
                Image(systemName: "eye").accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(UfuqTheme.ink)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .frame(minHeight: 52)
            .padding(.vertical, 8)
            .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.10), interactive: true)
            .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Preview \(fileName)")
    }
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
                HStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: "doc.text").foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)
                    Text(source.fileName).font(.subheadline.weight(.medium))
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                    if let document {
                        Text("\(document.pageCount) \(document.pageCount == 1 ? "page" : "pages")")
                            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
                .padding(UfuqTheme.contentSpacing)
                .ufuqGlass(radius: 16)
                .padding(.horizontal, UfuqTheme.contentSpacing)
                .padding(.vertical, UfuqTheme.contentSpacing)
                if let document {
                    CVPDFView(document: document)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .padding(.horizontal, UfuqTheme.contentSpacing)
                        .padding(.bottom, UfuqTheme.contentSpacing)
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
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(0..<8, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(UfuqTheme.ink.opacity(0.10))
                                .frame(maxWidth: index == 0 ? 160 : .infinity)
                                .frame(height: index == 0 ? 22 : 12)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ufuqGlass(radius: 16)
                    .padding(UfuqTheme.contentSpacing)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading CV")
                }
            }
            .background { WorkspaceBackground() }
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

struct CVPDFView: UIViewRepresentable {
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

/// An embedded, read-only thumbnail that opens the same document in a full reader.
struct ExpandablePDFPreview: View {
    let document: PDFDocument
    let fileName: String
    @State private var expanded = false

    var body: some View {
        Button { expanded = true } label: {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                HStack(spacing: 12) {
                    Image(systemName: "doc.text").foregroundStyle(UfuqTheme.action)
                    Text(fileName).font(.subheadline.weight(.semibold))
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .foregroundStyle(UfuqTheme.action)
                }
                .frame(minHeight: 44)
                CVPDFView(document: document)
                    .frame(height: 380)
                    .clipShape(RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                HStack {
                    Text("\(document.pageCount) \(document.pageCount == 1 ? "page" : "pages")")
                        .foregroundStyle(UfuqTheme.secondaryText)
                    Spacer()
                    Text("Tap to open PDF").foregroundStyle(UfuqTheme.action)
                }
                .font(.caption)
            }
            .foregroundStyle(UfuqTheme.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open full PDF: \(fileName), \(document.pageCount) pages")
        .accessibilityHint("Opens a full-screen reader with scrolling and zoom")
        .fullScreenCover(isPresented: $expanded) {
            NavigationStack {
                CVPDFView(document: document)
                    .padding(.horizontal, UfuqTheme.compactSpacing)
                    .background { WorkspaceBackground() }
                    .navigationTitle(fileName)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { expanded = false }.frame(minHeight: 44)
                        }
                    }
            }
            .tint(UfuqTheme.action)
        }
    }
}
