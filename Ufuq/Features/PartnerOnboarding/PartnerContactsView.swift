import FirebaseFirestore
import SwiftUI
import UfuqModels

private struct PartnerInventory {
    struct Contact: Identifiable {
        let id, name, email: String
        let member, active: Bool
    }
    let memberIDs: [String]
    let organization: String
    let contacts: [Contact]
}

struct PartnerContactsView: View {
    @Binding var account: UserAccount
    @Environment(AuthenticatedSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showSuccess) private var showSuccess
    @State private var inventory: PartnerInventory?
    @State private var targetID = ""
    @State private var action = Action.add
    @State private var confirming = false
    @State private var busy = false
    @State private var error: String?

    private enum Action: String, CaseIterable {
        case add, remove, transfer
        var title: String {
            switch self {
            case .add: "Add contact"
            case .remove: "Remove access"
            case .transfer: "Transfer ownership"
            }
        }
    }

    private var choices: [PartnerInventory.Contact] {
        (inventory?.contacts ?? []).filter { person in
            switch action {
            case .add: person.active && !person.member
            case .remove: person.member
            case .transfer: person.active
            }
        }
    }

    private var target: PartnerInventory.Contact? {
        choices.first { $0.id == targetID }
    }

    var body: some View {
        WorkspacePage(title: "Manage contacts") {
            Text(account.displayName).font(.title2.bold())
            if let inventory {
                Text(inventory.organization).foregroundStyle(UfuqTheme.secondaryText)
                if inventory.contacts.isEmpty {
                    ContentUnavailableView("No other approved contacts", systemImage: "person.badge.plus",
                        description: Text("Ask the new contact to register with their own work email and this organisation name. Approve their registration in Partners first."))
                } else {
                    controls(inventory).disabled(busy)
                }
            }
            if busy { ProgressView(inventory == nil ? "Loading contacts…" : "Updating access…") }
            if let error {
                Text(error).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                Button("Reload contacts") { Task { await request(nil) } }
                    .buttonStyle(DirectoryGlassButtonStyle()).disabled(busy)
            }
        }
        .task { if inventory == nil { await request(nil) } }
        .navigationBarBackButtonHidden(busy && inventory != nil)
        .ufuqConfirmation(action.title + "?", isPresented: $confirming) {
            Button(action.title, role: action == .add ? nil : .destructive) {
                Task { await request(action) }
            }
        } message: {
            Text(confirmation)
        }
    }

    private var confirmation: String {
        guard let target else { return "" }
        let recipient = "\(target.name) (\(target.email))"
        if action == .transfer {
            return "Move all of \(account.displayName)’s postings, applicants, offers and project access to \(recipient) and deactivate the previous account. Past decisions keep their original names."
        }
        let name = inventory?.organization ?? "this organisation"
        if action == .remove {
            return "Remove \(recipient) from \(name)? The organisation keeps its postings and projects."
        }
        return "Give \(recipient) access to all current and future work at \(name)? Their existing postings and projects will also join the organisation."
    }

    @ViewBuilder private func controls(_ data: PartnerInventory) -> some View {
        UfuqGlassCard {
            ForEach(Action.allCases, id: \.self) { option in
                Button {
                    action = option
                } label: {
                    HStack {
                        Text(option.title)
                        Spacer()
                        Image(systemName: option == action ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(option == action ? UfuqTheme.action : UfuqTheme.secondaryText)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(action == option ? .isSelected : [])
            }
            Divider()
            if choices.isEmpty {
                Text(action == .remove ? "No additional contacts." : "No eligible contacts.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            } else {
                Picker("Contact", selection: $targetID) {
                    Text("Choose a contact").tag("")
                    ForEach(choices) { person in
                        Text("\(person.name) · \(person.email)").tag(person.id)
                    }
                }.pickerStyle(.menu)
            }
            if let target {
                Text(target.email).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
        .onChange(of: action) { targetID = "" }
        if target != nil {
            Group {
                switch action {
                case .add:
                    Text("Includes all current and future postings, applicants, offers, projects and approvals.")
                case .remove:
                    Text("Removes access across the organisation. The account stays registered.")
                case .transfer:
                    Text("The selected contact becomes the owner. The previous account will be deactivated.")
                }
            }
            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            Button(action.title) { confirming = true }
                .buttonStyle(DirectoryGlassButtonStyle())
        }
    }

    @MainActor private func request(_ change: Action?) async {
        guard !busy, let actor = session.account, session.role == .coordinator else { return }
        busy = true
        error = nil
        defer { busy = false }
        if change == nil { inventory = nil; targetID = "" }
        do {
            if let change, let inventory, let target {
                try await save(change, target: target, inventory: inventory, actorID: actor.id)
                if change == .transfer { account.status = .suspended }
                CoordinatorRefreshCenter.shared.notifyDataDidChange()
                showSuccess(change == .transfer ? "Ownership transferred" : "Contact access updated")
                dismiss()
            } else if change == nil {
                inventory = try await loadInventory()
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = (error as? ContactError)?.message ?? "Couldn’t confirm access. Check your connection and reload."
        }
    }

    private struct ContactError: Error { let message: String }

    private func loadInventory() async throws -> PartnerInventory {
        let directory = try await FirebasePartnerDirectoryService().partners()
        let registrations = try await FirebasePartnerRegistrationService().allRegistrations()
        let approved = registrations.filter { $0.status == .approved }
        guard let org = approved.first(where: { $0.id == account.id })?.organizationName else {
            throw ContactError(message: "An approved registration is required.")
        }
        let memberships = Firestore.firestore().collection("partnerMemberships")
        let source = try await memberships.document(account.id).getDocument(source: .server)
        if let owner = source.get("ownerID") as? String, owner != account.id {
            let name = directory.first { $0.id == owner }?.displayName ?? "the primary contact"
            throw ContactError(message: "Manage this organisation through " + name + ".")
        }
        let ids = source.get("contactIDs") as? [String] ?? []
        let peers = Set(approved.filter { $0.organizationName == org }.map(\.id))
        var contacts: [PartnerInventory.Contact] = []
        for person in directory where person.id != account.id && peers.contains(person.id) &&
            person.roles == [.industryPartner] {
            let member = ids.contains(person.id)
            if !member {
                guard person.status == .active else { continue }
                let record = try await memberships.document(person.id).getDocument(source: .server)
                if record.exists && (record.get("ownerID") as? String != person.id ||
                    !(record.get("contactIDs") as? [String] ?? []).isEmpty) { continue }
            }
            contacts.append(.init(id: person.id, name: person.displayName, email: person.email,
                                  member: member, active: person.status == .active))
        }
        return PartnerInventory(memberIDs: ids, organization: org, contacts: contacts)
    }

    private func save(_ action: Action, target: PartnerInventory.Contact,
                      inventory: PartnerInventory, actorID: String) async throws {
        let db = Firestore.firestore()
        let source = account.id
        let transfer = action == .transfer
        let owner = transfer ? target.id : source
        let contacts = action == .add ? inventory.memberIDs + [target.id]
            : inventory.memberIDs.filter { $0 != target.id }
        let team = [owner] + contacts
        let origins = target.member ? [source] : [source, target.id]
        let listings = try await db.collection("opportunities").whereField("publisherID", in: origins)
            .getDocuments(source: .server)
        let projects = try await FirebaseProjectService().projects(uid: actorID, role: .coordinator)
            .filter { $0.industryPartnerIDs.first.map(origins.contains) == true }
        let op = db.collection("partnerOrganisationChanges").document()
        let batch = db.batch()
        let now = FieldValue.serverTimestamp()
        batch.setData(["actorID": actorID, "action": action.rawValue, "sourceID": source, "targetID": target.id,
                       "ownerID": owner, "contactIDs": contacts, "createdAt": now], forDocument: op)
        for id in Set([source, target.id] + inventory.memberIDs) {
            let included = team.contains(id)
            batch.setData(["ownerID": included ? owner : id, "contactIDs": included ? contacts : [],
                           "changeID": op.documentID], forDocument: db.collection("partnerMemberships").document(id))
        }
        for listing in listings.documents {
            batch.updateData(["publisherID": owner, "contactIDs": contacts, "partnerChangeID": op.documentID],
                             forDocument: listing.reference)
        }
        for project in projects {
            batch.updateData(["industryPartnerIDs": team, "partnerChangeID": op.documentID],
                             forDocument: db.collection("projects").document(project.id))
        }
        if transfer && account.status == .active {
            let audit = db.collection("partnerAccountAccessOperations").document(op.documentID)
            batch.updateData(["status": "suspended", "updatedAt": now, "partnerAccessOperationID": audit.documentID],
                             forDocument: db.collection("users").document(source))
            batch.setData(["id": audit.documentID, "actorID": actorID, "targetUID": source,
                           "fromStatus": "active", "toStatus": "suspended", "createdAt": now], forDocument: audit)
        }
        try await batch.commit()
    }
}
