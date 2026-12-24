import SwiftUI
import UfuqModels

private func participantName(_ id: String, project: Project, names: [String: String], uid: String) -> String {
    if id == uid { return "You" }
    if project.studentIDs.contains(id) {
        return names[id] ?? "Student \((project.studentIDs.firstIndex(of: id) ?? 0) + 1)"
    }
    if project.supervisorIDs.contains(id) {
        return project.supervisorDisplayName(for: id) ?? "Supervisor \((project.supervisorIDs.firstIndex(of: id) ?? 0) + 1)"
    }
    if project.industryPartnerIDs.contains(id) {
        return "Industry partner \((project.industryPartnerIDs.firstIndex(of: id) ?? 0) + 1)"
    }
    return "Former participant"
}

private extension ProjectMeeting {
    func displayName(_ id: String, project: Project, names: [String: String], uid: String) -> String {
        if id != uid && id == organizerID && coordinatorOrganized == true { return "Coordinator" }
        return participantName(id, project: project, names: names, uid: uid)
    }

    func canAddTeamsLink(uid: String, project: Project, at now: Date) -> Bool {
        project.status == .active && mode == .teams && teamsLink == nil &&
        canJoin(uid: uid) && startsAt > now && participantIDs.count <= 11 &&
        rescheduleStartsAt == nil
    }
}

struct TeamMeetingComposer: View {
    let projects: [Project]
    let uid: String
    let names: [String: String]
    let academicInvitees: [String: Set<String>]?
    let sent: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var projectID = ""
    @State private var invitees: Set<String> = []
    @State private var startsAt = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var mode = MeetingRequest.Mode.teams
    @State private var agenda = ""
    @State private var link = ""
    @State private var saving = false
    @State private var error: String?
    @State private var meetingID = UUID().uuidString

    private var project: Project? { projects.first { $0.id == projectID } }
    private var candidates: [String] {
        guard let project else { return [] }
        if let academicInvitees {
            let eligible = academicInvitees[project.id] ?? []
            return (project.studentIDs + project.supervisorIDs).filter { eligible.contains($0) }
        }
        var seen: Set<String> = [uid]
        return (project.studentIDs + project.supervisorIDs + project.industryPartnerIDs)
            .filter { seen.insert($0).inserted }
    }
    private var validLink: Bool {
        let value = link.trimmingCharacters(in: .whitespacesAndNewlines)
        return mode != .teams || value.isEmpty || MeetingRequest.teamsURL(value) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Project") {
                    if projects.count == 1 {
                        if let project { Text(project.title) }
                    } else {
                        Picker("Project", selection: $projectID) {
                            ForEach(projects) { project in Text(project.title).tag(project.id) }
                        }
                    }
                }
                if let project {
                    Section {
                        ForEach(candidates, id: \.self) { id in
                            let name = participantName(id, project: project, names: names, uid: uid)
                            let role = project.studentIDs.contains(id) ? "Student" : "Supervisor"
                            Toggle(academicInvitees == nil ? name : "\(names[id] ?? name) · \(role)",
                                   isOn: Binding(get: { invitees.contains(id) }, set: {
                                       if $0 { invitees.insert(id) } else { invitees.remove(id) }
                                   }))
                                .disabled(!invitees.contains(id) && invitees.count >= MeetingNotifications.maximumInvitees)
                        }
                    } header: {
                        Text("Invite participants")
                    } footer: {
                        Text("Invite up to 10 people. Each invitee responds separately.")
                    }
                }
                Section("Meeting") {
                    DatePicker("Date and time", selection: $startsAt, in: Date()...)
                        .meetingPickerRow()
                    Picker("Location", selection: $mode) {
                        Text("Microsoft Teams").tag(MeetingRequest.Mode.teams)
                        Text("On campus").tag(MeetingRequest.Mode.campus)
                    }
                    .meetingPickerRow()
                    if mode == .teams {
                        TextField("Teams link (optional)", text: $link)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        Text("Add the meeting link now or later so participants can join.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if !validLink {
                            Text("Enter a valid Microsoft Teams meeting link.").foregroundStyle(UfuqTheme.destructive)
                        }
                    }
                    TextField("Agenda", text: $agenda, axis: .vertical).lineLimit(2...5)
                    Text("\(agenda.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count) / \(MeetingRequest.limit)")
                        .font(.caption)
                        .foregroundStyle(agenda.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > MeetingRequest.limit
                                         ? UfuqTheme.destructive : .secondary)
                }
                if let error { Text(error).foregroundStyle(UfuqTheme.destructive) }
            }
            .navigationTitle(academicInvitees == nil ? "Request a meeting" : "Schedule a meeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Sending…" : "Send") { Task { await send() } }
                        .disabled(saving || invitees.isEmpty ||
                                  startsAt <= .now || MeetingRequest.validated(agenda) == nil || !validLink)
                }
            }
            .disabled(saving)
            .onAppear { projectID = projects.first?.id ?? "" }
            .onChange(of: projectID) { invitees = [] }
            .interactiveDismissDisabled(saving)
        }
    }

    private func send() async {
        guard let project, !saving, invitees.isSubset(of: Set(candidates)) else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await FirebaseTeamMeetingService().create(
                id: meetingID, project: project, organizerID: uid, invitees: invitees,
                startsAt: startsAt, mode: mode, agenda: agenda,
                teamsLink: mode == .teams ? link.trimmingCharacters(in: .whitespacesAndNewlines) : "",
                coordinator: academicInvitees != nil
            )
            sent()
        } catch {
            self.error = (error as? MeetingNotifications.ServiceError)?.localizedDescription
                ?? "Couldn’t send invitations. Check your project access and connection, then try again."
        }
    }
}

struct TeamMeetingRow: View {
    let meeting: ProjectMeeting
    let project: Project
    let uid: String
    let names: [String: String]
    let state: MeetingListState

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(meeting.agenda).font(.headline).lineLimit(2)
                Text(project.title).font(.subheadline)
                Text(meeting.startsAt, format: .dateTime.day().month().year().hour().minute())
                    .font(.subheadline.weight(.medium))
                Text(meeting.organizerID == uid ? "Organised by you" :
                     "Organised by \(meeting.displayName(meeting.organizerID, project: project, names: names, uid: uid))")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    MeetingStateBadge(state: state, rescheduling: meeting.rescheduleStartsAt != nil)
                    Text(meeting.mode == .teams ? "· Microsoft Teams" : "· On campus").foregroundStyle(.secondary)
                }.font(.footnote)
                if meeting.organizerID == uid && state != .allDeclined &&
                    meeting.canAddTeamsLink(uid: uid, project: project, at: .now) {
                    Label("Add a Teams link", systemImage: "link")
                        .font(.footnote.weight(.medium)).foregroundStyle(UfuqTheme.action)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .multilineTextAlignment(.leading)
    }
}

struct TeamMeetingDetails: View {
    private enum Action: Equatable {
        case respond(ProjectMeeting.Response), cancel, addLink, propose, reschedule(MeetingRequest.RescheduleResponse)
    }

    let meeting: ProjectMeeting
    let project: Project
    let uid: String
    let names: [String: String]
    let changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var action: Action?
    @State private var error: String?
    @State private var link = ""
    @State private var proposedStartsAt = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var confirmingCancel = false
    @FocusState private var typing: Bool

    private var saving: Bool { action != nil }
    private var linkValue: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var others: [String] { meeting.participantIDs.filter { $0 != uid } }
    private var identity: String {
        guard others.count == 1, let other = others.first else { return "Project meeting" }
        return meeting.displayName(other, project: project, names: names, uid: uid)
    }
    private var canAddLink: Bool {
        meeting.canAddTeamsLink(uid: uid, project: project, at: .now)
    }
    private var shouldPromptForLink: Bool {
        meeting.organizerID == uid && canAddLink &&
        meeting.listState(uid: uid, active: project.status == .active, at: .now) != .allDeclined
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Meeting details").font(.headline).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 62).frame(maxWidth: .infinity, minHeight: 44)
                .overlay(alignment: .trailing) {
                    Button("Done") { dismiss() }.font(.headline).foregroundStyle(UfuqTheme.action)
                        .frame(minWidth: 44, minHeight: 44).disabled(saving)
                }.padding(.horizontal, 20).padding(.top, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    MeetingDetailIdentity(name: identity, projectTitle: project.title, isGroup: others.count != 1)
                    MeetingDetailSchedule(startsAt: meeting.startsAt, mode: meeting.mode)
                    statusBanner
                    section("Agenda") {
                        Text(meeting.agenda).textSelection(.enabled)
                    }
                    section("Participants") {
                        ForEach(meeting.participantIDs, id: \.self) { id in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(meeting.displayName(id, project: project, names: names, uid: uid))
                                Spacer(minLength: 8)
                                Text(id == meeting.organizerID ? "Organiser" : meeting.responses[id]?.rawValue.capitalized ?? "Unavailable")
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            if id != meeting.participantIDs.last { Divider() }
                        }
                    }
                    if let proposed = meeting.rescheduleStartsAt {
                        section("Proposed new time") {
                            Text(proposed, format: .dateTime.weekday(.wide).day().month().year().hour().minute())
                                .font(.title3.bold())
                            if project.status == .active && meeting.canRespondToReschedule(uid: uid, at: .now) {
                                Text("Accept the new time, or decline it to keep the current meeting time.")
                                    .font(.footnote).foregroundStyle(.secondary)
                                Button(action == .reschedule(.accepted) ? "Accepting…" : "Accept new time") {
                                    Task { await respondToReschedule(.accepted) }
                                }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                                Button(action == .reschedule(.declined) ? "Declining…" : "Decline proposed time", role: .destructive) {
                                    Task { await respondToReschedule(.declined) }
                                }.frame(maxWidth: .infinity, minHeight: 44)
                            } else if project.status == .active && meeting.startsAt > .now && !meeting.cancelled {
                                Text("Waiting for invitees to respond.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            } else {
                                Text("This proposal is no longer actionable.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    } else if project.status == .active && meeting.canProposeReschedule(uid: uid, at: .now) {
                        section("Propose a new time") {
                            DatePicker("New time", selection: $proposedStartsAt, in: Date()...)
                                .datePickerStyle(.compact)
                            Button(action == .propose ? "Proposing…" : "Propose new time") {
                                Task { await proposeReschedule() }
                            }
                            .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                            .disabled(proposedStartsAt <= .now || proposedStartsAt == meeting.startsAt)
                        }
                    }
                    if project.status == .active && meeting.canRespond(uid: uid, at: .now) {
                        section("Your response") {
                            Button(action == .respond(.accepted) ? "Accepting…" : "Accept") {
                                Task { await respond(.accepted) }
                            }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                            Button(action == .respond(.declined) ? "Declining…" : "Decline", role: .destructive) {
                                Task { await respond(.declined) }
                            }.frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    if meeting.mode == .teams && meeting.canJoin(uid: uid) && project.status == .active {
                        section(shouldPromptForLink ? "Add a Teams link" : "Microsoft Teams") {
                            if let url = MeetingRequest.teamsURL(meeting.teamsLink) {
                                Button {
                                    openURL(url) { if !$0 { error = "Couldn’t open Teams. Try again." } }
                                } label: {
                                    Label("Join on Teams", systemImage: "video")
                                }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                            } else if canAddLink {
                                if shouldPromptForLink {
                                    Text("Add the Teams meeting link so participants can join.")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                TextField("Paste a Teams meeting link", text: $link)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                                    .focused($typing)
                                    .padding(14)
                                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                                if !linkValue.isEmpty && MeetingRequest.teamsURL(linkValue) == nil {
                                    Text("Enter a valid Microsoft Teams meeting link.")
                                        .font(.footnote).foregroundStyle(UfuqTheme.destructive)
                                }
                                Button(action == .addLink ? "Saving…" : "Save link") { Task { await addLink() } }
                                    .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                                    .disabled(MeetingRequest.teamsURL(linkValue) == nil)
                            } else {
                                Text("No Teams link was provided.").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(20).disabled(saving)
            }.scrollDismissesKeyboard(.interactively)
            if let error {
                Text(error).foregroundStyle(UfuqTheme.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 8)
            }
            if project.status == .active && meeting.canCancel(uid: uid, at: .now) {
                Button(action == .cancel ? "Cancelling…" : "Cancel meeting", role: .destructive) {
                    confirmingCancel = true
                }
                .font(.headline).foregroundStyle(UfuqTheme.destructive)
                .frame(maxWidth: .infinity, minHeight: 60)
                .disabled(saving)
                .overlay(alignment: .top) { Divider() }
            }
        }
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.background.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
        .alert("Cancel this meeting?", isPresented: $confirmingCancel) {
            Button("Keep meeting", role: .cancel) {}
            Button("Cancel meeting", role: .destructive) { Task { await cancel() } }
        } message: { Text("All invitees will see that it was cancelled.") }
    }

    private var statusBanner: some View {
        let state = meeting.listState(uid: uid, active: project.status == .active, at: .now)
        let badge = MeetingStateBadge(state: state, rescheduling: meeting.rescheduleStartsAt != nil)
        return badge
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(badge.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: UfuqTheme.controlRadius).strokeBorder(badge.tint.opacity(0.4)) }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.footnote.bold()).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func perform(_ currentAction: Action, operation: () async throws -> Void) async {
        guard !saving else { return }
        action = currentAction
        typing = false
        error = nil
        defer { action = nil }
        do {
            try await operation()
            changed()
        } catch {
            self.error = (error as? MeetingNotifications.ServiceError)?.localizedDescription
                ?? "Couldn’t update the meeting. Refresh and try again."
        }
    }

    private func respond(_ response: ProjectMeeting.Response) async {
        await perform(.respond(response)) { try await FirebaseTeamMeetingService().respond(meeting, uid: uid, response: response) }
    }

    private func cancel() async {
        await perform(.cancel) { try await FirebaseTeamMeetingService().cancel(meeting, uid: uid) }
    }

    private func addLink() async {
        await perform(.addLink) { try await FirebaseTeamMeetingService().addLink(meeting, uid: uid, link: linkValue) }
    }

    private func proposeReschedule() async {
        await perform(.propose) {
            try await FirebaseTeamMeetingService().proposeReschedule(meeting, uid: uid, startsAt: proposedStartsAt)
        }
    }

    private func respondToReschedule(_ response: MeetingRequest.RescheduleResponse) async {
        await perform(.reschedule(response)) {
            try await FirebaseTeamMeetingService().respondToReschedule(meeting, uid: uid, response: response)
        }
    }
}

private extension View {
    func meetingPickerRow() -> some View {
        padding(UfuqTheme.contentSpacing)
            .ufuqGlass(radius: UfuqTheme.controlRadius)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
