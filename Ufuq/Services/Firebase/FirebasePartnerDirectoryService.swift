import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
final class FirebasePartnerDirectoryService {
    func activePartners() async throws -> [UserAccount] {
        let snapshot = try await Firestore.firestore().collection("users")
            .whereField("roles", arrayContains: UserRole.industryPartner.rawValue)
            .whereField("status", isEqualTo: AccountStatus.active.rawValue)
            .getDocuments(source: .server)
        let accounts = try decode(snapshot.documents)
        guard accounts.allSatisfy({ $0.status == .active }) else {
            throw failure("A partner account has invalid status information.")
        }
        return accounts
    }

    func partners() async throws -> [UserAccount] {
        let snapshot = try await Firestore.firestore().collection("users")
            .whereField("roles", arrayContains: UserRole.industryPartner.rawValue)
            .getDocuments(source: .server)
        return try decode(snapshot.documents)
    }

    private func decode(_ documents: [QueryDocumentSnapshot]) throws -> [UserAccount] {
        let accounts = try documents.map { document in
            let account = try document.data(as: UserAccount.self)
            guard account.id == document.documentID, account.roles.contains(.industryPartner) else {
                throw failure("A partner account has invalid information.")
            }
            return account
        }
        return accounts.sorted {
            let order = $0.displayName.localizedCaseInsensitiveCompare($1.displayName)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    func setAccess(active: Bool, account: UserAccount) async throws {
        guard let actorID = Auth.auth().currentUser?.uid, actorID != account.id else {
            throw failure("An active coordinator account is required.")
        }
        let before: AccountStatus = active ? .suspended : .active
        let after: AccountStatus = active ? .active : .suspended
        guard account.roles == [.industryPartner], account.status == before else {
            throw failure("This account cannot be changed. Refresh and check its roles and status.")
        }
        let db = Firestore.firestore()
        let accountRef = db.collection("users").document(account.id)
        let operationRef = db.collection("partnerAccountAccessOperations").document()
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let current = try transaction.getDocument(accountRef).data(as: UserAccount.self)
                guard current.id == account.id, current.roles == [.industryPartner], current.status == before else {
                    throw NSError(domain: "PartnerDirectory", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "The account changed. Refresh and try again."])
                }
                transaction.updateData([
                    "status": after.rawValue, "updatedAt": FieldValue.serverTimestamp(),
                    "partnerAccessOperationID": operationRef.documentID
                ], forDocument: accountRef)
                transaction.setData([
                    "id": operationRef.documentID, "targetUID": account.id, "actorID": actorID,
                    "fromStatus": before.rawValue, "toStatus": after.rawValue, "createdAt": FieldValue.serverTimestamp()
                ], forDocument: operationRef)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "PartnerDirectory", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
