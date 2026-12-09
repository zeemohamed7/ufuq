import Foundation

extension DocumentReference {
    /// Restrict fetched/saved links to the exact versioned PDF for this owner and ID.
    public func isValidCloudinaryCV(cloudName: String) -> Bool {
        guard contentType == "application/pdf", byteCount > 0, byteCount <= 10 * 1024 * 1024,
              storagePath == "cvs/\(uploadedBy)/\(id)", let downloadURL,
              let url = URLComponents(url: downloadURL, resolvingAgainstBaseURL: false),
              url.scheme == "https", url.host == "res.cloudinary.com", url.port == nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        let prefix = "/\(cloudName)/raw/upload/"
        guard url.path.hasPrefix(prefix) else { return false }
        let remainder = String(url.path.dropFirst(prefix.count))
        guard let slash = remainder.firstIndex(of: "/"),
              String(remainder[..<slash]).range(of: "^v[0-9]+$", options: .regularExpression) != nil else { return false }
        return String(remainder[remainder.index(after: slash)...]) == storagePath + ".pdf"
    }
}
