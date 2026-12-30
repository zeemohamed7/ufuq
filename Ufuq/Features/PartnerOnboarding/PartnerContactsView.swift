import FirebaseFirestore
import SwiftUI
import UfuqModels

private struct PartnerInventory: Decodable {
    struct Contact: Identifiable, Decodable {
        let id, name, email: String
    }
    struct Assignment: Identifiable, Decodable {
        let id, title: String
        let contacts: [String]
    }
    let organization: String
    let contacts: [Contact]
    let postings, projects: [Assignment]
}

struct PartnerContactsView: View {
    @Binding var account: UserAccount
    @Environment(AuthenticatedSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showSuccess) private var showSuccess
    @State private var inventory: PartnerInventory?
    @State private var targetID = ""
    @State private var postingIDs: Set<String> = []
    @State private var projectIDs: Set<String> = []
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

    private var target: PartnerInventory.Contact? {
        inventory?.contacts.first { $0.id == targetID }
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
        let verb = action == .add ? "Grant access to" : "Remove access for"
        return "\(verb) \(recipient) across \(postingIDs.count) postings and \(projectIDs.count) projects?"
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
            Picker("Contact", selection: $targetID) {
                Text("Choose a contact").tag("")
                ForEach(data.contacts) { person in
                    Text("\(person.name) · \(person.email)").tag(person.id)
                }
            }.pickerStyle(.menu)
            if let target {
                Text(target.email).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
        .onChange(of: action) { clearSelection() }
        .onChange(of: targetID) { clearSelection() }
        if target != nil {
            if action == .transfer {
                Text("All work transfers to the selected contact. The previous account will be deactivated.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            } else {
                assignments("Postings", note: "Includes applicants, CVs and offers.", data.postings, $postingIDs)
                assignments("Projects", note: "Includes files, team discussions and approvals.", data.projects, $projectIDs)
            }
            Button(action.title) { confirming = true }
                .buttonStyle(DirectoryGlassButtonStyle())
                .disabled(action != .transfer && postingIDs.isEmpty && projectIDs.isEmpty)
        }
    }

    private func assignments(_ title: String, note: String, _ rows: [PartnerInventory.Assignment],
                             _ selected: Binding<Set<String>>) -> some View {
        let choices = rows.filter { $0.contacts.contains(targetID) == (action == .remove) }
        return UfuqGlassCard {
            Text(title).font(.headline)
            Text(note).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            if choices.isEmpty {
                Text("No matching \(title.lowercased())").font(.subheadline)
            }
            ForEach(choices) { row in
                Toggle(row.title.isEmpty ? "Untitled draft" : row.title, isOn: Binding(
                    get: { selected.wrappedValue.contains(row.id) },
                    set: { enabled in
                        if enabled { selected.wrappedValue.insert(row.id) }
                        else { selected.wrappedValue.remove(row.id) }
                    }
                )).tint(UfuqTheme.action).frame(minHeight: 44)
            }
        }
    }

    private func clearSelection() {
        postingIDs.removeAll()
        projectIDs.removeAll()
    }

    @MainActor private func request(_ change: Action?) async {
        guard !busy, let actor = session.account, session.role == .coordinator else { return }
        busy = true
        error = nil
        defer { busy = false }
        if change == nil { inventory = nil; targetID = ""; clearSelection() }
        let ref = Firestore.firestore().collection("partnerContactRequests").document()
        do {
            try await ref.setData([
                "actorID": actor.id, "sourceID": account.id, "targetID": targetID,
                "action": change?.rawValue ?? "inventory", "status": "pending",
                "postingIDs": Array(postingIDs), "projectIDs": Array(projectIDs),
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
