import SwiftUI
import UfuqModels
import UniformTypeIdentifiers

struct CVDocumentView: View {
    let viewModel: ProfileViewModel
    @State private var showPicker = false
    @State private var preview: CVPreviewSource?
    @State private var fileError: String?
    @State private var showSuccess = false
    @State private var successCount = 0

    var body: some View {
        WorkspacePage(title: "CV document") {
            if showSuccess {
                successBanner
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let message = viewModel.cvError ?? fileError {
                errorCard(message)
            }
            if let cv = viewModel.profile?.cv {
                uploadedCard(cv)
            } else {
                emptyCard
            }
            tip
        }
        .animation(.easeInOut(duration: 0.25), value: showSuccess)
        .sensoryFeedback(.success, trigger: successCount)
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url):
                Task {
                    do {
                        let file = try await CVFile.read(at: url)
                        await viewModel.uploadCV(file)
                        announceSuccessIfSaved()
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

    // MARK: - Success confirmation

    private var successBanner: some View {
        Label("CV uploaded and saved to your profile", systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.green)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    /// Shows the banner only when the upload really finished and the profile was updated.
    private func announceSuccessIfSaved() {
        guard viewModel.cvError == nil, viewModel.pendingCV == nil else { return }
        successCount += 1
        showSuccess = true
        let current = successCount
        Task {
            try? await Task.sleep(for: .seconds(3))
            if current == successCount { showSuccess = false }
        }
    }

    // MARK: - Cards

    private var emptyCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.badge.arrow.up")
                .font(.system(size: 40))
                .foregroundStyle(UfuqTheme.action)
            VStack(spacing: 4) {
                Text("Upload your CV").font(.headline)
                Text("Add a PDF so you can apply to opportunities that need a CV.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            uploadButton(title: "Upload PDF", emphasis: .primary)
        }
        .frame(maxWidth: .infinity)
        .padding(UfuqTheme.spacing)
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius, style: .continuous)
                .strokeBorder(UfuqTheme.action.opacity(0.5),
                              style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .allowsHitTesting(false)
        }
        .foregroundStyle(UfuqTheme.ink)
    }

    private func uploadedCard(_ cv: UfuqModels.DocumentReference) -> some View {
        UfuqGlassCard {
            HStack(spacing: 14) {
                Image(systemName: "doc.text.fill")
                    .font(.title2)
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 52, height: 52)
                    .background(UfuqTheme.action.opacity(0.15),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(cv.fileName).font(.headline).lineLimit(2)
                    Text("\(cv.uploadedAt.formatted(date: .abbreviated, time: .omitted)) · \(ByteCountFormatter.string(fromByteCount: Int64(cv.byteCount), countStyle: .file))")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            Label("Saved to your profile", systemImage: "checkmark.seal.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.green.opacity(0.15), in: Capsule())
            HStack(spacing: 10) {
                Button("Preview CV") { preview = CVPreviewSource(document: cv) }
                    .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
                uploadButton(title: "Replace CV", emphasis: .primary)
            }
        }
    }

    private func uploadButton(title: String, emphasis: UfuqActionButtonStyle.Emphasis) -> some View {
        Button {
            fileError = nil
            showPicker = true
        } label: {
            if viewModel.uploadingCV {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Uploading…")
                }
            } else {
                Text(title)
            }
        }
        .buttonStyle(UfuqActionButtonStyle(emphasis: emphasis))
        .disabled(viewModel.uploadingCV || viewModel.profile == nil)
    }

    private func errorCard(_ message: String) -> some View {
        UfuqGlassCard {
            Label("CV problem", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(message).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            if viewModel.pendingCV != nil {
                Button("Retry saving") {
                    Task {
                        await viewModel.savePendingCV()
                        announceSuccessIfSaved()
                    }
                }
                .buttonStyle(UfuqActionButtonStyle(emphasis: .secondary))
            }
        }
    }

    private var tip: some View {
        Label("Use a PDF with selectable text. Scanned images can't be read for CV-based recommendations.",
              systemImage: "lightbulb")
            .font(.footnote)
            .foregroundStyle(UfuqTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
