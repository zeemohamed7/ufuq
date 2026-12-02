import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

/// First backend slice: sign in and read the user's trusted role assignment.
/// No client registration or role writes: staff provision users for this prototype.
@MainActor
final class FirebaseAccountService {
    enum ServiceError: LocalizedError {
        case notConfigured, accessNotProvisioned
        case missingAccountField(String)
        var errorDescription: String? {
            switch self {
            case .missingAccountField(let field): "Your Ufuq account record is missing the required field ‘\(field)’. Ask your coordinator to complete your account setup."
            case .notConfigured: "Firebase is not configured on this device."
            case .accessNotProvisioned: "Your account does not have active Ufuq access. Contact your coordinator."
            }
        }
    }

    func signIn(email: String, password: String) async throws -> UserAccount {
        try requireConfiguration()
        let result = try await Auth.auth().signIn(
            withEmail: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        do {
            return try await loadAccount(uid: result.user.uid)
        } catch {
            // Do not retain an authenticated session that failed the Ufuq access check.
            try? Auth.auth().signOut()
            throw error
        }
    }

    func restoreAccount() async throws -> UserAccount? {
        try requireConfiguration()
        guard let user = Auth.auth().currentUser else { return nil }
        do { return try await loadAccount(uid: user.uid) }
        catch {
            try? Auth.auth().signOut()
            throw error
        }
    }

    func signOut() throws {
        try requireConfiguration()
        try Auth.auth().signOut()
    }

    private func loadAccount(uid: String) async throws -> UserAccount {
        // Server-only read prevents cached permissions from granting entry offline.
        let snapshot = try await Firestore.firestore().collection("users").document(uid)
            .getDocument(source: .server)
        guard snapshot.exists else { throw ServiceError.accessNotProvisioned }
        let account: UserAccount
        do {
            account = try snapshot.data(as: UserAccount.self)
        } catch DecodingError.keyNotFound(let key, let context) {
            let path = (context.codingPath + [key]).map(\.stringValue).joined(separator: ".")
            throw ServiceError.missingAccountField(path)
        }
        guard account.id == uid, account.status == .active, !account.roles.isEmpty else {
            throw ServiceError.accessNotProvisioned
        }
        return account
    }

    private func requireConfiguration() throws {
        guard FirebaseBootstrap.status == .ready else { throw ServiceError.notConfigured }
    }
}
