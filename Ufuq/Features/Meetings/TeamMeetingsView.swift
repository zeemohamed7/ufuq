import SwiftUI
import UfuqModels

func participantName(_ id: String, project: Project, names: [String: String], uid: String) -> String {
    if id == uid { return "You" }
    if project.studentIDs.contains(id) {
        return names[id] ?? "Student \((project.studentIDs.firstIndex(of: id) ?? 0) + 1)"
    }
    if project.supervisorIDs.contains(id) {
        return project.supervisorDisplayName(for: id) ?? "Supervisor \((project.supervisorIDs.firstIndex(of: id) ?? 0) + 1)"
    }
    if project.industryPartnerIDs.contains(id) {
        if let name = names[id]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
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
    @Environment(AuthenticatedSession.self) private var authentication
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
                    MeetingSummary(userID: others.count == 1 ? others.first : nil, name: identity, project: project.title, startsAt: meeting.startsAt,
                                   mode: meeting.mode, agenda: meeting.agenda, group: others.count != 1) { statusBanner }
                    MeetingAttendanceView(meeting: .team(meeting), project: project, names: names)
                    participantsCard
                    if let proposed = meeting.rescheduleStartsAt {
                        VStack(spacing: 12) {
                            ProposedMeetingTimeCard(date: proposed, message:
                                project.status == .active && meeting.canRespondToReschedule(uid: uid, at: .now)
                                    ? "Declining keeps your current meeting time."
                                    : project.status == .active && meeting.startsAt > .now && !meeting.cancelled
                                        ? "Waiting for the other participants to respond."
                                        : "This proposal is no longer actionable.")
                            if project.status == .active && meeting.canRespondToReschedule(uid: uid, at: .now) {
                                Button(action == .reschedule(.accepted) ? "Accepting…" : "Accept new time") {
                                    Task { await respondToReschedule(.accepted) }
                                }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                                Button(action == .reschedule(.declined) ? "Declining…" : "Decline proposed time", role: .destructive) {
                                    Task { await respondToReschedule(.declined) }
                                }.frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                    } else if project.status == .active && meeting.canProposeReschedule(uid: uid, at: .now, studentIDs: project.studentIDs) {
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
                                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                                }
                                TextField("Paste a Teams meeting link", text: $link)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                                    .focused($typing)
                                    .padding(14)
                                    .ufuqGlass(radius: UfuqTheme.controlRadius)
                                if !linkValue.isEmpty && MeetingRequest.teamsURL(linkValue) == nil {
                                    Text("Enter a valid Microsoft Teams meeting link.")
                                        .font(.footnote).foregroundStyle(UfuqTheme.destructive)
                                }
                                Button(action == .addLink ? "Saving…" : "Save link") { Task { await addLink() } }
                                    .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                                    .disabled(MeetingRequest.teamsURL(linkValue) == nil)
                            } else {
                                Text("No Teams link was provided.").foregroundStyle(UfuqTheme.secondaryText)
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
        .ufuqConfirmation("Cancel this meeting?", isPresented: $confirmingCancel, cancelTitle: "Keep meeting") {
            Button("Cancel meeting", role: .destructive) { Task { await cancel() } }
        } message: { Text("All invitees will see that it was cancelled.") }
    }

    private var statusBanner: some View {
        let state = meeting.listState(uid: uid, active: project.status == .active, at: .now)
        return MeetingStateBadge(state: state, rescheduling: meeting.rescheduleStartsAt != nil)
    }

    private var participantsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Participants", systemImage: "person.2")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("\(meeting.participantIDs.count)")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
            VStack(spacing: 0) {
                ForEach(meeting.participantIDs, id: \.self) { id in
                    participantRow(id)
                    if id != meeting.participantIDs.last {
                        Divider().padding(.leading, 56)
                    }
                }
            }
        }
        .padding(UfuqTheme.spacing)
        .ufuqGlass(radius: UfuqTheme.radius)
    }

    private func participantRow(_ id: String) -> some View {
        let name = id == uid
            ? authentication.account?.displayName ?? "You"
            : meeting.displayName(id, project: project, names: names, uid: uid)
        return HStack(alignment: .center, spacing: 12) {
            UserAvatar(userID: id, name: name, size: 44)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    participantNameLabel(name, isYou: id == uid)
                    Spacer(minLength: 0)
                    participantStatus(id)
                }
                VStack(alignment: .leading, spacing: 8) {
                    participantNameLabel(name, isYou: id == uid)
                    participantStatus(id)
                }
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func participantNameLabel(_ name: String, isYou: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if isYou { Text("You").font(.caption).foregroundStyle(UfuqTheme.secondaryText) }
        }
    }

    private func participantStatus(_ id: String) -> some View {
        let status: (title: String, symbol: String, tint: Color)
        if id == meeting.organizerID {
            status = ("Organiser", "person.crop.circle.badge.checkmark", UfuqTheme.action)
        } else {
            status = switch meeting.responses[id] {
            case .accepted: ("Accepted", "checkmark.circle", UfuqTheme.success)
            case .pending: ("Pending", "clock", UfuqTheme.gold)
            case .declined: ("Declined", "minus.circle", UfuqTheme.secondaryText)
            case nil: ("Unavailable", "questionmark.circle", UfuqTheme.secondaryText)
            }
        }
        return Label(status.title, systemImage: status.symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(status.tint)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(status.tint.opacity(0.1), in: Capsule())
            .fixedSize()
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.footnote.bold()).foregroundStyle(UfuqTheme.secondaryText)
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
            try await FirebaseTeamMeetingService().proposeReschedule(meeting, project: project, uid: uid, startsAt: proposedStartsAt)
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
