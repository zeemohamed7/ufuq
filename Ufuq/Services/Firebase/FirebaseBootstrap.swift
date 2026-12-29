import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseStorage
import Foundation

/// Configures Firebase only when this developer has supplied a valid local plist.
@MainActor
enum FirebaseBootstrap {
    enum Status: Equatable {
        case notConfigured
        case invalidConfiguration
        case ready
    }

    static private(set) var status: Status = .notConfigured
    private static var emulatorsConfigured = false

    static func configure() {
        if FirebaseApp.app() == nil {
            guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") else {
                status = .notConfigured
                return
            }
            guard let options = FirebaseOptions(contentsOfFile: path),
                  options.bundleID == Bundle.main.bundleIdentifier,
                  let projectID = options.projectID, !projectID.isEmpty,
                  let apiKey = options.apiKey, !apiKey.isEmpty else {
                status = .invalidConfiguration
                return
            }
            FirebaseApp.configure(options: options)
        }

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--use-firebase-emulators") {
            configureEmulators()
        }
        #endif
        status = .ready
    }

    #if DEBUG
    private static func configureEmulators() {
        guard !emulatorsConfigured else { return }
        let host = ProcessInfo.processInfo.environment["UFUQ_FIREBASE_EMULATOR_HOST"] ?? "127.0.0.1"
        Auth.auth().useEmulator(withHost: host, port: 9099)
        // The local emulator serves plaintext gRPC. Keep demo data out of the hosted disk cache.
        let firestore = Firestore.firestore()
        let settings = firestore.settings
        settings.host = "\(host):8080"
        settings.isSSLEnabled = false
        settings.cacheSettings = MemoryCacheSettings()
        firestore.settings = settings
        Storage.storage().useEmulator(withHost: host, port: 9199)
        emulatorsConfigured = true
    }
    #endif
}

// Only the demo's reserved asset version is served by tools/demo-files.mjs.
enum DemoAsset {
    nonisolated static func source(for url: URL) -> URL {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--use-firebase-emulators"),
           url.absoluteString.hasPrefix("https://res.cloudinary.com/hkzrvbvf/raw/upload/v000000/"),
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.scheme = "http"
            components.host = "127.0.0.1"
            components.port = 9376
            return components.url ?? url
        }
        #endif
        return url
    }
}
