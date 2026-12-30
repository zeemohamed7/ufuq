import SwiftUI
import UfuqModels

struct ChatParticipantLabel: View {
    let person: DiscussionMember
    let isMe: Bool

    var body: some View {
        HStack {
            UserAvatar(userID: person.id, name: person.name)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(person.name + (isMe ? " · You" : "")).bold()
                Text(person.role).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }
}

struct GroupRoomInfo: View {
    let room: ProjectRoom
    let project: Project
    let members: [DiscussionMember]
    let uid: String

    @State private var renaming = false
    @State private var title = ""
    @State private var adding = false
    @State private var search = ""
    @State private var candidates: [DiscussionMember]?
    @State private var pending: Pending?
    @State private var saving = false
    @State private var error: String?
    @Environment(\.showSuccess) private var showSuccess

    private var canManage: Bool { room.adminID == uid && project.status == .active }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private struct Pending: Identifiable {
        let id = UUID()
        let edit: ProjectRoom.Edit
        let action: String
        let explanation: String
        let destructive: Bool
    }

    var body: some View {
        if saving { UfuqLoadingView("Updating group…") }
        if let error { UfuqFeedback(kind: .error, message: error) }
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            if canManage { controls }
            UfuqGlassCard {
                Text("Participants (\(room.memberIDs.count))").font(.headline)
                ForEach(members) { person in
                    if person.id != members.first?.id { Divider() }
                    HStack {
                        ChatParticipantLabel(person: person, isMe: person.id == uid)
                        Spacer()
                        if person.id == room.adminID {
                            Text("Admin").font(.caption.bold()).foregroundStyle(UfuqTheme.action)
                        } else if canManage {
                            memberMenu(person)
                        }
                    }
                }
            }
        }
        .disabled(saving)
        .alert(item: $pending) { choice in
            Alert(title: Text(choice.action), message: Text(choice.explanation),
                  primaryButton: choice.destructive
                    ? .destructive(Text(choice.action)) { save(choice.edit) }
                    : .default(Text(choice.action)) { save(choice.edit) },
                  secondaryButton: .cancel())
        }
    }

    @ViewBuilder private var controls: some View {
        if renaming {
            UfuqGlassCard {
                TextField("Group name", text: $title).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Cancel") { renaming = false }
                    Spacer()
                    Text("\(cleanTitle.count)/60").font(.caption)
                    Button("Save") { save(.rename(cleanTitle)) }
                        .disabled(cleanTitle.isEmpty || cleanTitle.count > 60 || cleanTitle == room.title)
                }.frame(minHeight: 44)
            }
        } else {
            Button {
                title = room.title
                renaming = true
            } label: { Label("Rename group", systemImage: "pencil") }
                .buttonStyle(DirectoryGlassButtonStyle())
        }

        if room.memberIDs.count >= 20 {
            Text("This group has reached its 20-person limit.").font(.footnote)
        } else {
            Button {
                search = ""
                adding.toggle()
            } label: {
                Label(adding ? "Cancel adding" : "Add participant", systemImage: "person.badge.plus")
            }
            .buttonStyle(DirectoryGlassButtonStyle())
            if adding {
                UfuqGlassCard {
                    UfuqSearchField(title: "Search project members", text: $search)
                    if let candidates {
                        let matches = candidates.filter {
                            !room.memberIDs.contains($0.id) &&
                            (search.isEmpty || $0.name.localizedStandardContains(search))
                        }
                        if matches.isEmpty {
                            Text("No other matching project members.").foregroundStyle(.secondary)
                        }
                        ForEach(matches) { person in
                            Button {
                                let edit: ProjectRoom.Edit = person.role == "Coordinator" ? .addCoordinator(person.id) : .add(person.id)
                                pending = Pending(edit: edit, action: "Add participant",
                                    explanation: "\(person.name) will be able to read the entire group history.",
                                    destructive: false)
                            } label: {
                                HStack {
                                    ChatParticipantLabel(person: person, isMe: false)
                                    Spacer()
                                    Image(systemName: "plus.circle").foregroundStyle(UfuqTheme.action)
                                }.frame(minHeight: 44)
                            }.buttonStyle(.plain)
                        }
                    } else { UfuqLoadingView("Loading project members…") }
                }
                .task(id: project.studentIDs + project.supervisorIDs + project.industryPartnerIDs + project.coordinatorIDs) {
                    candidates = nil
                    var roster = await DiscussionMember.roster(project)
                    if project.studentIDs.contains(uid) {
                        do {
                            if let coordinator = try await DiscussionMember.coordinatorCandidate(for: project),
                               !roster.contains(where: { $0.id == coordinator.id }) {
                                roster.append(coordinator)
                            }
                        } catch {
                            if !Task.isCancelled { self.error = "Couldn’t load the coordinator. Reopen Add participant to retry." }
                        }
                    }
                    if !Task.isCancelled { candidates = roster }
                }
            }
        }
    }

    private func memberMenu(_ person: DiscussionMember) -> some View {
        Menu {
            Button("Transfer admin", systemImage: "person.badge.key") {
                pending = Pending(edit: .transfer(person.id), action: "Transfer admin",
                    explanation: "\(person.name) will manage this group. You’ll remain a regular member.",
                    destructive: false)
            }
            Button("Remove from group", systemImage: "person.badge.minus", role: .destructive) {
                pending = Pending(edit: .remove(person.id), action: "Remove from group",
                    explanation: "\(person.name) will lose access to this chat. Their project access stays the same.",
                    destructive: true)
            }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
        }.accessibilityLabel("Manage \(person.name)")
    }

    private func save(_ edit: ProjectRoom.Edit) {
        guard canManage, !saving else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await room.update(projectID: project.id, edit: edit)
                renaming = false
                adding = false
                let message = switch edit {
                case .rename: "Group renamed"
                case .add, .addCoordinator: "Participant added"
                case .remove: "Participant removed"
                case .transfer: "Admin transferred"
                }
                showSuccess(message)
            } catch {
                self.error = "Couldn’t update the group. Check your connection, project access and group permissions."
            }
        }
    }
}
