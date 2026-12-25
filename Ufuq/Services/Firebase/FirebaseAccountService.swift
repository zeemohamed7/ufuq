import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

/// First backend slice: sign in and read the user's trusted role assignment.
/// Partner registration requests do not grant active access or write roles.
@MainActor
final class FirebaseAccountService {
    enum ServiceError: LocalizedError {
        case notConfigured, accessNotProvisioned
        case invalidDisplayName, invalidAcademicDirectory
        case missingAccountField(String)
        var errorDescription: String? {
            switch self {
            case .invalidDisplayName:
                "Enter a name of up to 120 characters without an @ symbol."
            case .invalidAcademicDirectory:
                "Your academic directory projection is invalid. Contact your coordinator."
            case .missingAccountField(let field): "Your Ufuq account record is missing the required field ‘\(field)’. Ask your coordinator to complete your account setup."
            case .notConfigured: "Firebase is not configured on this device."
            case .accessNotProvisioned: "Your account does not have active Ufuq access. Contact your coordinator."
            }
        }
    }

    enum Access {
        case active(UserAccount)
        case partner(IndustryPartnerRegistration?)
    }

    func signIn(email: String, password: String) async throws -> Access {
        try requireConfiguration()
        let result = try await Auth.auth().signIn(
            withEmail: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        do {
            return try await loadAccess(uid: result.user.uid)
        } catch {
            // Do not retain an authenticated session that failed the Ufuq access check.
            try? Auth.auth().signOut()
            throw error
        }
    }

    func sendPasswordReset(email: String) async throws {
        try requireConfiguration()
        do {
            try await Auth.auth().sendPasswordReset(
                withEmail: email.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch let error as NSError where error.code == AuthErrorCode.userNotFound.rawValue {
            // Avoid revealing whether an email address has a Ufuq account.
        }
    }

    func restoreAccess() async throws -> Access? {
        try requireConfiguration()
        guard let user = Auth.auth().currentUser else { return nil }
        // Keep Firebase Auth's persisted session when the account document is
        // temporarily unavailable. A failed server read must not silently log
        // the user out; the next restore attempt can revalidate access.
        return try await loadAccess(uid: user.uid)
    }

    func signOut() throws {
        try requireConfiguration()
        try Auth.auth().signOut()
    }

    func updateDisplayName(_ proposedName: String, coordinatorIntroduction: String? = nil) async throws {
        try requireConfiguration()
        guard let user = Auth.auth().currentUser else {
            throw ServiceError.accessNotProvisioned
        }
        let displayName = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !displayName.isEmpty, !displayName.contains("@"), displayName.count <= 120 else {
            throw ServiceError.invalidDisplayName
        }

        let db = Firestore.firestore()
        let accountRef = db.collection("users").document(user.uid)
        let account = try await accountRef.getDocument(source: .server)
        guard account.exists, let roles = account.data()?["roles"] as? [String] else {
            throw ServiceError.accessNotProvisioned
        }
        if let coordinatorIntroduction {
            guard roles.contains("coordinator"), coordinatorIntroduction.count <= 1000 else {
                throw NSError(domain: "CoordinatorProfile", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Use a description of 1,000 characters or fewer."])
            }
        }
        let sync = try await db.collection("academicDirectorySync").document(user.uid)
            .getDocument(source: .server)
        let cohortIDs: [String]
        if sync.exists {
            guard sync.data()?["id"] as? String == user.uid,
                  let ids = sync.data()?["cohortIDs"] as? [String],
                  let lastID = sync.data()?["lastCohortID"] as? String,
                  ids.contains(lastID),
                  Set(ids).count == ids.count,
                  ids.count <= 499 else {
                throw ServiceError.invalidAcademicDirectory
            }
            cohortIDs = ids
        } else if roles.contains("student") || roles.contains("supervisor") {
            throw ServiceError.invalidAcademicDirectory
        } else {
            cohortIDs = []
        }

        let batch = db.batch()
        let now = FieldValue.serverTimestamp()
        var accountChanges: [String: Any] = ["displayName": displayName, "updatedAt": now]
        if let coordinatorIntroduction { accountChanges["introduction"] = coordinatorIntroduction }
        batch.updateData(accountChanges, forDocument: accountRef)

        for cohortID in cohortIDs {
            let projectionRef = db.collection("academicDirectory")
                .document(cohortID).collection("accounts").document(user.uid)
            let projection = try await projectionRef.getDocument(source: .server)
            guard projection.exists, projection.data()?["id"] as? String == user.uid,
                  projection.data()?["cohortID"] as? String == cohortID else {
                throw ServiceError.invalidAcademicDirectory
            }
            batch.updateData([
                "displayName": displayName,
                "updatedAt": now
            ], forDocument: projectionRef)

            let managementRef = db.collection("academicAccountManagement")
                .document(cohortID).collection("accounts").document(user.uid)
            batch.updateData([
                "displayName": displayName,
                "updatedAt": now
            ], forDocument: managementRef)
        }
        if roles.contains("student") {
            let projects = try await FirebaseProjectService().projects(uid: user.uid, role: .student)
            for project in projects {
                let display = db.collection("projects").document(project.id)
                    .collection("studentDisplay").document(user.uid)
                batch.setData(["displayName": displayName], forDocument: display)
            }
        }
        try await batch.commit()
    }

    private func loadAccess(uid: String) async throws -> Access {
        // Server-only read prevents cached permissions from granting entry offline.
        let snapshot = try await Firestore.firestore().collection("users").document(uid)
            .getDocument(source: .server)
        if !snapshot.exists {
            let registration = try await Firestore.firestore().collection("industryPartnerRegistrations")
                .document(uid).getDocument(source: .server)
            if registration.exists {
                let request = try registration.data(as: IndustryPartnerRegistration.self)
                guard request.id == uid else { throw ServiceError.accessNotProvisioned }
                return .partner(request)
            }
            return .partner(nil)
        }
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
        return .active(account)
    }

    private func requireConfiguration() throws {
        guard FirebaseBootstrap.status == .ready else { throw ServiceError.notConfigured }
    }
}
