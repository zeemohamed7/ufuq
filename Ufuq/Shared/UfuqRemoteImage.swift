import SwiftUI

/// Versioned cover photos and avatars only. Never cache evidence or private documents here.
@MainActor
final class UfuqImageCache {
    static let shared = UfuqImageCache()
    private let images = NSCache<NSURL, UIImage>()
    private var pending: [URL: Task<UIImage, Error>] = [:]
    private let session = URLSession(configuration: .ephemeral)

    private init() {
        images.totalCostLimit = 32 * 1024 * 1024
        images.countLimit = 80
    }

    func clear() {
        for task in pending.values { task.cancel() }
        pending.removeAll()
        images.removeAllObjects()
    }

    func image(for url: URL) async throws -> UIImage {
        guard url.scheme == "https" else { throw URLError(.badURL) }
        if let image = images.object(forKey: url as NSURL) { return image }
        if let task = pending[url] { return try await task.value }
        let task = Task {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let image = UIImage(data: data) else { throw URLError(.cannotDecodeContentData) }
            let prepared = await image.byPreparingForDisplay() ?? image
            try Task.checkCancellation()
            if let cg = prepared.cgImage {
                images.setObject(prepared, forKey: url as NSURL, cost: cg.bytesPerRow * cg.height)
            }
            return prepared
        }
        pending[url] = task
        defer { if pending[url] == task { pending[url] = nil } }
        return try await task.value
    }
}

struct UfuqRemoteImage<Content: View>: View {
    let url: URL?
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var result: (url: URL, phase: AsyncImagePhase)?

    var body: some View {
        content(result?.url == url ? result?.phase ?? .empty : .empty)
            .task(id: url) {
                guard let url else { result = nil; return }
                do {
                    let image = try await UfuqImageCache.shared.image(for: url)
                    try Task.checkCancellation()
                    result = (url, .success(Image(uiImage: image)))
                } catch {
                    if !Task.isCancelled { result = (url, .failure(error)) }
                }
            }
    }
}
