import FirebaseFirestore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import UfuqModels

struct ProjectFilesView: View {
    @Environment(\.showSuccess) private var showSuccess
    let projectID: String
    @Environment(AuthenticatedSession.self) private var session
    @State private var project: Project?
    @State private var files: [ProjectFile] = []
    @State private var cursor: DocumentSnapshot?
    @State private var loadingMore = false
    @State private var pageFailed = false
    @State private var loading = true
    @State private var loadFailed = false
    @State private var picking = false
    @State private var preview: ProjectFile?
    @State private var removing: ProjectFile?
    @State private var operation: String?
    @State private var failure: String?
    @State private var loadID = UUID()
    @State private var fileLimit = 10
    @State private var filesListener: ListenerRegistration?
    @State private var listenerID = UUID()
    @State private var visible = false

    private var service: FirebaseProjectFileService { FirebaseProjectFileService(projectID: projectID) }
    private var key: String { "\(projectID)/\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")" }
    private var canUpload: Bool {
        guard let account = session.account, let role = session.role else { return false }
        return project?.canUploadFiles(uid: account.id, role: role) == true
    }

    var body: some View {
        WorkspacePage(title: "Shared files") {
            if let project {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("PROJECT")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                    Text(project.title)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("PDFs shared with your project team.")
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
                fileSection
            } else if loading {
                UfuqPageLoadingView("Loading project…").frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView("Project unavailable", systemImage: "folder.badge.questionmark",
                    description: Text("Check your connection and project access."))
                retry
            }
        }
        .task(id: key) {
            visible = true
            fileLimit = 10
            files = []
            project = nil
            preview = nil
            removing = nil
            failure = nil
            await load()
        }
        .onDisappear {
            visible = false
            loadID = UUID()
            stopListening()
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await load() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url): Task { await upload(url) }
            case .failure: failure = "Couldn’t open this PDF. Choose a different file."
            }
        }
        .sheet(item: $preview) { file in
            ProjectPDFPreview(fileName: file.fileName) { try await service.download(file) }
        }
        .alert("Remove this PDF from the project?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { file in
            Button("Remove file", role: .destructive) { Task { await delete(file) } }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { file in
            Text("The team will lose access to \(file.fileName). Copies already downloaded will remain.")
        }
    }

    private var retry: some View {
        Button("Try again") { Task { await load() } }.disabled(loading)
    }

    private var fileSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack {
                Text("Files").font(.headline).accessibilityAddTraits(.isHeader)
                if !loading && !loadFailed && !files.isEmpty {
                    Text(cursor == nil ? "\(files.count)" : "\(files.count)+").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                Spacer()
            }
            .padding(.top, UfuqTheme.compactSpacing)

            if let operation { UfuqLoadingView(operation) }
            if let failure { Text(failure).foregroundStyle(UfuqTheme.destructive).font(.subheadline) }

            if loading && files.isEmpty {
                UfuqLoadingView("Loading files…")
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if loadFailed {
                VStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2).foregroundStyle(UfuqTheme.destructive)
                    Text("Couldn’t load files").font(.headline)
                    Text("Check your connection and project access.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    retry.foregroundStyle(UfuqTheme.action)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, UfuqTheme.spacing)
            } else if files.isEmpty {
                VStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: "doc.on.doc")
                        .font(.title2)
                        .foregroundStyle(UfuqTheme.action)
                        .frame(width: 64, height: 64)
                        .background(UfuqTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
                        .accessibilityHidden(true)
                    Text("No files yet").font(.headline)
                    Text(canUpload ? "Upload a PDF to share it with your project team." :
                         "Files shared by your project team will appear here.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, UfuqTheme.spacing)
            } else {
                LazyVStack(spacing: UfuqTheme.contentSpacing) {
                    ForEach(files) { file in
                        UfuqGlassCard { fileRow(file) }
                    }
                }
                if loadingMore {
                    UfuqLoadingView("Loading more files…")
                } else if let cursor {
                    if pageFailed {
                        UfuqFeedback(kind: .error, message: "Couldn’t load more files.") {
                            Task { await loadMore(after: cursor) }
                        }
                    } else {
                        Button("Load more files") { Task { await loadMore(after: cursor) } }
                            .buttonStyle(DirectoryGlassButtonStyle())
                            .disabled(loading || operation != nil)
                    }
                }
            }

            if canUpload {
                Button { picking = true } label: {
                    Label("Upload PDF", systemImage: "plus")
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
                .disabled(loading || operation != nil)
                Text("PDF up to 7 MiB.")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
        }.padding(.bottom, 32)
    }

    private func fileRow(_ file: ProjectFile) -> some View {
        HStack(spacing: 6) {
            Button { preview = file } label: {
                HStack(spacing: 12) {
                    Image(systemName: "doc.richtext").foregroundStyle(UfuqTheme.action)
                        .frame(width: 38, height: 38)
                        .background(UfuqTheme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(file.fileName).font(.subheadline.bold()).lineLimit(2).truncationMode(.middle)
                        Text("PDF · \(file.byteCount.formatted(.byteCount(style: .file))) · \(file.uploadedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                        Text(file.uploaderName).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).multilineTextAlignment(.leading)
            if canUpload && session.account?.id == file.uploadedBy {
                Button(role: .destructive) { removing = file } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }.accessibilityLabel("Remove \(file.fileName)")
            }
        }.disabled(operation != nil)
    }

    private func load() async {
        stopListening()
        let token = UUID()
        let requestedKey = key
        loadID = token
        loadingMore = false
        pageFailed = false
        cursor = nil
        loading = true
        defer { if token == loadID { loading = false } }
        do {
            let current = try await FirebaseProjectMessagingService().project(id: projectID)
            let records = try? await service.list(limit: fileLimit)
            guard token == loadID, requestedKey == key, visible, !Task.isCancelled else { return }
            project = current
            files = records?.files ?? []
            cursor = records?.next
            loadFailed = records == nil
            if records != nil { startListening() }
        } catch {
            guard token == loadID, requestedKey == key, visible, !Task.isCancelled else { return }
            project = nil
            files = []
        }
    }

    private func loadMore(after cursor: DocumentSnapshot) async {
        guard !loading, !loadingMore, operation == nil, self.cursor === cursor else { return }
        let token = loadID
        let requestedKey = key
        let nextLimit = fileLimit + 10
        loadingMore = true
        pageFailed = false
        defer { if token == loadID { loadingMore = false } }
        do {
            let page = try await service.list(limit: nextLimit)
            guard token == loadID, requestedKey == key, visible, !Task.isCancelled else { return }
            fileLimit = nextLimit
            files = page.files
            self.cursor = page.next
            startListening()
        } catch {
            guard token == loadID, requestedKey == key, visible, !Task.isCancelled else { return }
            pageFailed = true
        }
    }

    private func stopListening() {
        filesListener?.remove()
        filesListener = nil
        listenerID = UUID()
    }

    private func startListening() {
        stopListening()
        guard visible, project != nil, session.account != nil else { return }
        let token = listenerID
        let generation = loadID
        let requestedKey = key
        filesListener = service.listen(limit: fileLimit) { result in
            Task { @MainActor in
                guard visible, token == listenerID, generation == loadID, requestedKey == key else { return }
                switch result {
                case .success(let page):
                    files = page.files
                    cursor = page.next
                    loadFailed = false
                case .failure:
                    loadFailed = true
                }
            }
        }
    }

    private func upload(_ url: URL) async {
        guard operation == nil, canUpload, let account = session.account, let role = session.role else { return }
        operation = "Uploading PDF…"
        failure = nil
        defer { operation = nil }
        do {
            try await service.upload(url: url, account: account, role: role)
            showSuccess("File shared with the project")
            await load()
        } catch let error as CVFile.ValidationError { failure = error.localizedDescription }
        catch let error as EncryptedPDFStore.Failure { failure = error.localizedDescription }
        catch { failure = "Couldn’t upload. Check your connection and project access." }
    }

    private func delete(_ file: ProjectFile) async {
        guard operation == nil, canUpload, session.account?.id == file.uploadedBy else { return }
        operation = "Removing file…"
        failure = nil
        defer { operation = nil }
        do {
            try await service.delete(file)
            showSuccess("File removed")
            await load()
        } catch { failure = "Couldn’t remove this file. Refresh and try again." }
    }
}

private struct PDFExport: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ProjectPDFPreview: View {
    let fileName: String
    let download: () async throws -> Data
    @Environment(\.dismiss) private var dismiss
    @State private var document: PDFDocument?
    @State private var export: PDFExport?
    @State private var saving = false
    @State private var failed = false
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            VStack {
                if let document {
                    CVPDFView(document: document)
                    if saveFailed { Text("Couldn’t save the PDF. Try again.").foregroundStyle(UfuqTheme.destructive) }
                    Button { saving = true } label: {
                        Label("Save to Files", systemImage: "square.and.arrow.down")
                    }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule()).padding()
                } else if failed {
                    Text("This file is unavailable or could not be opened.")
                    Button("Try again") { Task { await load() } }
                } else { UfuqLoadingView("Opening PDF…") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { WorkspaceBackground() }
            .navigationTitle(fileName).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await load() }
            .fileExporter(isPresented: $saving, document: export, contentType: .pdf,
                          defaultFilename: String(fileName.dropLast(4))) { result in
                if case .failure = result { saveFailed = true } else { saveFailed = false }
            }
        }
    }

    private func load() async {
        failed = false
        do {
            let bytes = try await download()
            guard let pdf = PDFDocument(data: bytes), !pdf.isLocked, pdf.pageCount > 0 else { failed = true; return }
            document = pdf
            export = PDFExport(data: bytes)
        } catch { failed = true }
    }
}
