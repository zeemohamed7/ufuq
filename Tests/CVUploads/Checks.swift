import Foundation
import PDFKit

@main
struct CVFileChecks {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let pdf = PDFDocument()
        let page = PDFPage()
        page.setBounds(CGRect(x: 0, y: 0, width: 612, height: 792), for: .mediaBox)
        pdf.insert(page, at: 0)
        let bytes = pdf.dataRepresentation()!
        let validURL = directory.appendingPathComponent("CV.pdf")
        try bytes.write(to: validURL)
        let valid = try await CVFile.read(at: validURL)
        assert(valid.name == "CV.pdf" && valid.data == bytes)
        let downloaded = try CVFile.validate(data: bytes, name: "Stored CV.pdf")
        assert(downloaded.name == "Stored CV.pdf" && downloaded.data == bytes)

        for (name, contents, expected) in [
            ("empty.pdf", Data(), CVFile.ValidationError.invalidPDF),
            ("renamed.pdf", Data("plain text".utf8), .invalidPDF),
            ("broken.pdf", Data("%PDF-not a document".utf8), .invalidPDF),
            ("oversized.pdf", Data(repeating: 0, count: 10 * 1024 * 1024 + 1), .tooLarge)
        ] {
            let url = directory.appendingPathComponent(name)
            try contents.write(to: url)
            do {
                _ = try await CVFile.read(at: url)
                fatalError("Expected validation to reject \(name)")
            } catch let error as CVFile.ValidationError {
                assert(error == expected, "Unexpected validation error for \(name)")
            }
        }
        print("CV file validation checks passed")
    }
}
