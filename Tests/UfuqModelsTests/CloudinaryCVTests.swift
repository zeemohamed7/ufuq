import Foundation
import Testing
@testable import UfuqModels

@Test func cloudinaryCVRequiresExactHTTPSVersionedOwnerPath() {
    let base = "https://res.cloudinary.com/cloud/raw/upload/v123/cvs/student/version.pdf"
    func record(_ url: String) -> DocumentReference {
        DocumentReference(id: "version", storagePath: "cvs/student/version", fileName: "CV.pdf",
            contentType: "application/pdf", byteCount: 100, uploadedBy: "student",
            uploadedAt: Date(), downloadURL: URL(string: url))
    }
    #expect(record(base).isValidCloudinaryCV(cloudName: "cloud"))
    for url in [
        base.replacingOccurrences(of: "https:", with: "http:"),
        base.replacingOccurrences(of: "res.cloudinary.com", with: "evil.example"),
        base.replacingOccurrences(of: "/cloud/", with: "/other/"),
        base.replacingOccurrences(of: "/student/", with: "/other/"),
        base.replacingOccurrences(of: "/v123/", with: "/unversioned/"),
        base + "?token=value", base + "#fragment"
    ] {
        #expect(!record(url).isValidCloudinaryCV(cloudName: "cloud"))
    }
}

@Test func documentReferencePreservesLinksAndDecodesLegacyMetadata() throws {
    let legacy = DocumentReference(id: "version", storagePath: "cvs/student/version", fileName: "CV.pdf",
        contentType: "application/pdf", byteCount: 100, uploadedBy: "student", uploadedAt: Date())
    #expect(try JSONDecoder().decode(DocumentReference.self, from: JSONEncoder().encode(legacy)).downloadURL == nil)
    var linked = legacy
    linked.downloadURL = URL(string: "https://res.cloudinary.com/cloud/raw/upload/v123/cvs/student/version.pdf")
    #expect(try JSONDecoder().decode(DocumentReference.self, from: JSONEncoder().encode(linked)).downloadURL == linked.downloadURL)
}
