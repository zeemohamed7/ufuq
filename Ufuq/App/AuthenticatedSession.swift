import SwiftUI
import UfuqModels

@MainActor
@Observable
final class AuthenticatedSession {
    private(set) var account: UserAccount?
    private(set) var role: UserRole?
    private(set) var busy = false
    var errorMessage: String?
    private let service = FirebaseAccountService()

    func signIn(email: String, password: String) async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        defer { busy = false }
        do {
            let verified = try await service.signIn(email: email, password: password)
            account = verified
            role = verified.roles.first
        } catch {
            account = nil
            role = nil
            errorMessage = error.localizedDescription
        }
    }

    func selectRole(_ selected: UserRole) {
        guard account?.roles.contains(selected) == true else { return }
        role = selected
    }

    /// Demo mode must not inherit a Firebase session persisted by the SDK.
    func beginDemo() -> Bool {
        if FirebaseBootstrap.status == .ready {
            do { try service.signOut() }
            catch { errorMessage = error.localizedDescription; return false }
        }
        account = nil
        role = nil
        errorMessage = nil
        return true
    }

    func signOut() {
        do {
            try service.signOut()
            account = nil
            role = nil
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}
