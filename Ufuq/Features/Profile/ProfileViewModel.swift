import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class ProfileViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    let account: UserAccount
    private(set) var profile: StudentProfile?   // nil = no profile document yet
    private(set) var state: LoadState = .loading

    init(account: UserAccount) { self.account = account }

    func load() async {
        state = .loading
        do {
            let document = try await Firestore.firestore()
                .collection("studentProfiles").document(account.id)
                .getDocument(source: .server)
            if document.exists {
                let value = try document.data(as: StudentProfile.self)
                guard value.id == account.id else {
                    state = .failed("Your profile has an invalid ID.")
                    return
                }
                profile = value
            } else {
                profile = nil
            }
            state = .loaded
        } catch {
            // A permission error must not look like "no profile yet".
            state = .failed(error.localizedDescription)
        }
    }

    // "Sara Alsobah" -> "SA", for the round avatar
    var initials: String {
        account.displayName.split(separator: " ").prefix(2)
            .compactMap { $0.first }.map(String.init).joined().uppercased()
    }

    // "ID0001 · Bachelor of ICT", shown under the name (Figma)
    var studentLine: String? {
        guard let profile else { return nil }
        return "\(profile.studentNumber) · \(profile.programme)"
    }
}
