import Foundation
import PDFKit
import ImageIO

/// Validated PDF bytes shared by the application and profile upload entry points.
struct CVFile: Sendable {
    let data: Data
    let name: String
    static let maximumByteCount = 10 * 1024 * 1024

    private init(data: Data, name: String) {
        self.data = data
        self.name = name
    }

    enum ValidationError: LocalizedError {
        case invalidPDF, tooLarge, invalidName

        var errorDescription: String? {
            switch self {
            case .invalidPDF: "Choose a readable PDF document."
            case .tooLarge: "Your CV must be 10 MiB or smaller."
            case .invalidName: "Choose a PDF with a filename of 255 characters or fewer."
            }
        }
    }

    static func validate(data: Data, name: String) throws -> CVFile {
        guard name.count <= 255 else { throw ValidationError.invalidName }
        guard data.count <= maximumByteCount else { throw ValidationError.tooLarge }
        guard !data.isEmpty, let document = PDFDocument(data: data), document.pageCount > 0 else {
            throw ValidationError.invalidPDF
        }
        return CVFile(data: data, name: name)
    }

    static func read(at url: URL, forBlocker: Bool = false) async throws -> CVFile {
        try await Task.detached(priority: .userInitiated) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            var coordinationError: NSError?
            var result: Result<CVFile, Error>?
            // Coordination lets Files providers materialize an iCloud/third-party document.
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges,
                                            error: &coordinationError) { readableURL in
                result = Result {
                    let name = url.lastPathComponent
                    guard name.count <= 255 else { throw ValidationError.invalidName }
                    let limit = forBlocker ? EncryptedPDFStore.maximumSize : maximumByteCount
                    let handle = try FileHandle(forReadingFrom: readableURL)
                    defer { try? handle.close() }
                    // A bounded read also protects against a file changing after the picker opens.
                    let data = try handle.read(upToCount: limit + 1) ?? Data()
                    guard data.count <= limit else { throw ValidationError.tooLarge }
                    if forBlocker {
                        return try blockerPDF(data: data, url: url)
                    }
                    return try validate(data: data, name: name)
                }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw ValidationError.invalidPDF }
            return try result.get()
        }.value
    }

    private static func blockerPDF(data: Data, url: URL) throws -> CVFile {
        if url.pathExtension.lowercased() == "pdf" {
            guard PDFDocument(data: data)?.isLocked == false else { throw ValidationError.invalidPDF }
            return try validate(data: data, name: url.lastPathComponent)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3072
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let page = PDFPage(image: UIImage(cgImage: image)) else { throw ValidationError.invalidPDF }
        let pdf = PDFDocument()
        pdf.insert(page, at: 0)
        guard let bytes = pdf.dataRepresentation(), bytes.count <= EncryptedPDFStore.maximumSize else {
            throw ValidationError.tooLarge
        }
        return try validate(data: bytes, name: url.deletingPathExtension().lastPathComponent + ".pdf")
    }
}
