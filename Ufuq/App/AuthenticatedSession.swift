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

    /// Restores the Firebase session and revalidates the trusted Ufuq account.
    /// A cached Firebase user is not sufficient to enter the app: the account
    /// document must still be active and contain an assigned role.
    func restore() async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        defer { busy = false }
        do {
            guard let restored = try await service.restoreAccount() else {
                account = nil
                role = nil
                return
            }
            account = restored
            role = restored.roles.first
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

    func signOut() {
        do {
            try service.signOut()
            account = nil
            role = nil
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}
