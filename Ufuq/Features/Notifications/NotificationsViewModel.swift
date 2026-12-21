import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class NotificationsViewModel {
    let account: UserAccount
    let role: UserRole
    private(set) var items: [AppNotification] = []
    private(set) var pendingRegistrations: [IndustryPartnerRegistration] = []
    private(set) var loading = false
    private(set) var canLoadMore = false
    private(set) var errorMessage: String?
    private var cursor: DocumentSnapshot?
    private var markingRead: Set<String> = []

    init(account: UserAccount, role: UserRole = .student) {
        self.account = account
        self.role = role
    }

    func load(reset: Bool = true) async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        guard FirebaseBootstrap.status == .ready else {
            errorMessage = "Firebase is not configured."
            return
        }
        do {
            var query: Query = Firestore.firestore().collection("users").document(account.id)
                .collection("notifications").order(by: "createdAt", descending: true).limit(to: 50)
            if !reset, let cursor { query = query.start(afterDocument: cursor) }
            let page = try await query.getDocuments(source: .server)
            var invalid = false
            let records = page.documents.compactMap { document -> AppNotification? in
                guard let item = try? document.data(as: AppNotification.self),
                      item.id == document.documentID, item.recipientID == account.id else {
                    invalid = true
                    return nil
                }
                return item
            }
            if reset {
                items = records
            } else {
                let existing = Set(items.map(\.id))
                items.append(contentsOf: records.filter { !existing.contains($0.id) })
            }
            cursor = page.documents.last
            canLoadMore = page.documents.count == 50

            if role == .coordinator, reset {
                do {
                    pendingRegistrations = try await FirebasePartnerRegistrationService().pendingRequests()
                } catch {
                    pendingRegistrations = []
                    if !invalid {
                        errorMessage = error.localizedDescription
                    }
                }
            } else if role != .coordinator {
                pendingRegistrations = []
            }

            if invalid { errorMessage = "Some notifications have invalid metadata and could not be displayed." }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func markRead(_ item: AppNotification) async {
        guard item.readAt == nil, !markingRead.contains(item.id) else { return }
        markingRead.insert(item.id)
        defer { markingRead.remove(item.id) }
        do {
            try await Firestore.firestore().collection("users").document(account.id)
                .collection("notifications").document(item.id)
                .updateData(["readAt": FieldValue.serverTimestamp()])
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].readAt = Date()
            }
        } catch {
            errorMessage = "The notification opened, but marking it as read failed. \(error.localizedDescription)"
        }
    }
}
