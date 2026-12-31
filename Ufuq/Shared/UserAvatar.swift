import SwiftUI
// The SDK listener predates Swift Sendable annotations; removal is safe on termination.
@preconcurrency import FirebaseFirestore
import UfuqModels

/// A current profile photo, with initials while absent, loading, or unavailable.
/// Other people's photos come from a photo-only projection, never private accounts.
struct UserAvatar: View {
    let userID: String?
    let name: String
    var photoURL: URL? = nil
    var size: CGFloat = 40
    var tint: Color = UfuqTheme.action
    @Environment(AuthenticatedSession.self) private var session
    @State private var resolvedURL: URL?
    @State private var receivedProjection = false

    private struct Photo: Decodable { let avatar: CloudinaryImage? }

    private var url: URL? {
        if let userID, session.account?.id == userID { return session.account?.avatar?.secureURL }
        return receivedProjection ? resolvedURL : photoURL
    }

    var body: some View {
        UfuqRemoteImage(url: url?.scheme == "https" ? url : nil) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(tint.opacity(0.15))
                    let initials = String(name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first))
                    if initials.isEmpty {
                        Image(systemName: "person.fill")
                    } else {
                        Text(initials.uppercased()).lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .font(.system(size: size * 0.35, weight: .semibold))
                .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: "\(session.account?.id ?? "")/\(userID ?? "")") {
            receivedProjection = false
            resolvedURL = nil
            guard let viewer = session.account?.id, let userID,
                  !userID.isEmpty, !userID.contains("/"), userID != viewer else { return }
            let (updates, continuation) = AsyncStream<URL?>.makeStream()
            let listener = Firestore.firestore().collection("profilePhotos").document(userID)
                .addSnapshotListener { document, error in
                    guard error == nil, let document else { continuation.finish(); return }
                    // Older photos are mirrored when their owner signs in again.
                    guard document.exists else { return }
                    let image = try? document.data(as: Photo.self).avatar
                    let valid = image.flatMap { ProfilePhotoPolicy.isValid($0, ownerID: userID) ? $0.secureURL : nil }
                    continuation.yield(valid)
                }
            // Keep teardown in the task that owns the Firestore registration.
            defer { listener.remove() }
            for await url in updates {
                guard !Task.isCancelled else { break }
                resolvedURL = url
                receivedProjection = true
            }
        }
    }
}
