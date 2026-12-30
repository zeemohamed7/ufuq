import FirebaseFirestore
import SwiftUI
import UfuqModels

private struct PartnerInventory: Decodable {
    struct Contact: Identifiable, Decodable {
        let id, name, email: String
        let member, active: Bool
    }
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
        .alert(action.title + "?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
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
        let ref = Firestore.firestore().collection("partnerOrganisationRequests").document()
        do {
            try await ref.setData([
                "actorID": actor.id, "sourceID": account.id, "targetID": targetID,
                "action": change?.rawValue ?? "inventory", "status": "pending",
                "createdAt": FieldValue.serverTimestamp()
            ])
            for delay in [250, 500, 750, 1000, 1500, 2000, 3000, 4000, 5000, 6000, 7000, 8000, 9000, 10000, 11000] {
                try await Task.sleep(for: .milliseconds(delay))
                let result = try await ref.getDocument(source: .server)
                guard session.account?.id == actor.id, session.role == .coordinator else { return }
                switch result.get("status") as? String {
                case "done":
                    if let change {
                        if change == .transfer { account.status = .suspended }
                        CoordinatorRefreshCenter.shared.notifyDataDidChange()
                        showSuccess(change == .transfer ? "Ownership transferred" : "Contact access updated")
                        dismiss()
                    } else {
                        inventory = try result.data(as: PartnerInventory.self)
                    }
                    return
                case "failed":
                    error = result.get("message") as? String ?? "Couldn’t update access."
                    return
                default: continue
                }
            }
            error = "Still waiting for the partner service. Refresh the directory before trying again."
        } catch {
            if !Task.isCancelled { self.error = "Couldn’t confirm the request. Check your connection and reload." }
        }
    }
}
