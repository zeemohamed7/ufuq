import SwiftUI
import UfuqModels
import UniformTypeIdentifiers

struct CVDocumentView: View {
    let viewModel: ProfileViewModel
    @State private var showPicker = false
    @State private var preview: CVPreviewSource?
    @State private var fileError: String?

    var body: some View {
        WorkspacePage(title: "CV document") {
            currentCV
            if let message = viewModel.cvError ?? fileError {
                UfuqCard {
                    Label("CV problem", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(message).font(.subheadline).foregroundStyle(.secondary)
                    if viewModel.pendingCV != nil {
                        Button("Retry saving") {
                            Task { await viewModel.savePendingCV() }
                        }
                        .buttonStyle(WorkspaceActionStyle())
                    }
                }
            }
            Button {
                fileError = nil
                showPicker = true
            } label: {
                if viewModel.uploadingCV {
                    ProgressView()
                } else {
                    Text(viewModel.profile?.cv == nil ? "Upload PDF" : "Replace CV")
                }
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(viewModel.uploadingCV || viewModel.profile == nil)

            Text("Your CV is stored as a link-accessible PDF. Anyone who has the link can open it. Maximum size is 10 MiB.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url):
                Task {
                    do {
                        let file = try await CVFile.read(at: url)
                        await viewModel.uploadCV(file)
                    } catch {
                        fileError = error.localizedDescription
                    }
                }
            case .failure(let error):
                fileError = error.localizedDescription
            }
        }
        .sheet(item: $preview) { source in
            CVPreviewSheet(source: source, uid: viewModel.account.id)
        }
    }

    @ViewBuilder
    private var currentCV: some View {
        if let cv = viewModel.profile?.cv {
            UfuqCard {
                Label(cv.fileName, systemImage: "doc.text")
                    .font(.headline)
                Text("Uploaded \(cv.uploadedAt.formatted(date: .abbreviated, time: .omitted)) · \(ByteCountFormatter.string(fromByteCount: Int64(cv.byteCount), countStyle: .file))")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Preview CV") {
                    preview = CVPreviewSource(document: cv)
                }
                .buttonStyle(WorkspaceActionStyle())
            }
        } else {
            UfuqCard {
                Label("No CV uploaded yet", systemImage: "doc.badge.plus")
                    .font(.headline)
                Text("Upload a PDF so you can apply to opportunities that need a CV.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
