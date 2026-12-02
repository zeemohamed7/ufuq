import FirebaseCore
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

    static func configure() {
        guard FirebaseApp.app() == nil else { status = .ready; return }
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
        status = .ready
    }
}
