import SwiftUI
import UniformTypeIdentifiers
import UfuqModels

struct BlockerEvidencePicker: View {
    @Binding var files: [CVFile]
    @Binding var reading: Bool
    var existingCount = 0
    @State private var picking = false
    @State private var failure: String?

    private var remaining: Int { ProjectBlocker.attachmentLimit - existingCount - files.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(existingCount == 0 ? "Evidence (optional)" : "Additional evidence (optional)")
                .font(.subheadline.bold())
            ForEach(files.indices, id: \.self) { index in
                HStack {
                    Label(files[index].name, systemImage: "doc.text")
                        .lineLimit(2).truncationMode(.middle)
                    Spacer()
                    Button {
                        files.remove(at: index)
                        failure = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Remove \(files[index].name)")
                }
                .font(.subheadline)
            }
            if remaining > 0 {
                Button { picking = true } label: {
                    Label(reading ? "Reading files…" : "Attach files", systemImage: "paperclip")
                }
                .buttonStyle(DirectoryGlassButtonStyle())
            }
            Text("Up to 3 files per report, 7 MiB each. Images are saved as PDFs.")
                .font(.caption).foregroundStyle(.secondary)
            if let failure { Text(failure).font(.footnote).foregroundStyle(UfuqTheme.destructive) }
        }
        .disabled(reading)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf, .png, .jpeg, .heic],
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else {
                failure = "Couldn’t open the selected files."
                return
            }
            guard urls.count <= remaining else {
                failure = "You can add \(remaining) more \(remaining == 1 ? "file" : "files")."
                return
            }
            reading = true
            failure = nil
            Task {
                defer { reading = false }
                do {
                    var selection: [CVFile] = []
                    for url in urls {
                        selection.append(try await CVFile.read(at: url, forBlocker: true))
                    }
                    files.append(contentsOf: selection)
                } catch {
                    failure = "Choose readable PDFs or images up to 7 MiB each."
                }
            }
        }
    }
}

struct BlockerEvidenceList: View {
    let files: [ProjectBlocker.Attachment]
    let reportID: String
    let service: FirebaseProjectBlockerService
    @State private var preview: ProjectBlocker.Attachment?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Evidence").font(.subheadline.bold())
            ForEach(files) { file in
                Button { preview = file } label: {
                    Label(file.name, systemImage: "doc.text")
                        .lineLimit(2).truncationMode(.middle)
                }
                .buttonStyle(DirectoryGlassButtonStyle())
            }
        }
        .sheet(item: $preview) { file in
            ProjectPDFPreview(fileName: file.name) {
                try await service.download(reportID: reportID, attachmentID: file.id)
            }
        }
    }
}
