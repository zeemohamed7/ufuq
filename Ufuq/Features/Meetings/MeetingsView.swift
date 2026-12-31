import SwiftUI
import UfuqModels

private enum MeetingListItem: Identifiable {
    case request(MeetingRequest)
    case team(ProjectMeeting)

    var id: String {
        switch self {
        case .request(let meeting): "request/\(meeting.projectID)/\(meeting.id)"
        case .team(let meeting): "team/\(meeting.projectID)/\(meeting.id)"
        }
    }

    var startsAt: Date {
        switch self {
        case .request(let meeting): meeting.startsAt
        case .team(let meeting): meeting.startsAt
        }
    }

    func state(uid: String, role: UserRole, inbox: FirebaseMeetingService.Inbox, at now: Date) -> MeetingListState {
        switch self {
        case .request(let meeting):
            meeting.listState(uid: uid, role: role, active: inbox.active(meeting), at: now)
        case .team(let meeting):
            meeting.listState(uid: uid, active: inbox.project(meeting.projectID)?.status == .active, at: now)
        }
    }
}

struct MeetingStateBadge: View {
    let state: MeetingListState
    let rescheduling: Bool

    private var title: String {
        switch state {
        case .responseNeeded: rescheduling ? "New time: response needed" : "Your response needed"
        case .waiting: rescheduling ? "New time: waiting for responses" : "Waiting for responses"
        case .confirmed: "Confirmed"
        case .declined: "Declined"
        case .allDeclined: "All invitees declined"
        case .cancelled: "Cancelled"
        case .past: "Time passed"
        case .expired: "Invitation expired"
        case .inactive: "Project inactive"
        }
    }

    var tint: Color {
        switch state {
        case .responseNeeded, .waiting: UfuqTheme.gold
        case .confirmed: UfuqTheme.success
        default: .secondary
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(title).foregroundStyle(tint).bold()
        }
    }
}

struct MeetingsView: View {
    var projectID: String?
    @Environment(AuthenticatedSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var inbox = FirebaseMeetingService.Inbox()
    @State private var loading = true
    @State private var failed = false
    @State private var composingTeam = false
    @State private var selected: MeetingRequest?
    @State private var selectedTeam: ProjectMeeting?
    @State private var teamMeetings: [ProjectMeeting] = []
    @State private var teamFailed = false
    @Environment(\.showSuccess) private var showSuccess
    @State private var refreshID = UUID()
    @State private var visibleCount = 5

    private var key: String {
        "\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")/\(projectID ?? "")"
    }

    private var teamProjects: [Project] {
        guard let uid = session.account?.id, let role = session.role else { return [] }
        return inbox.projects.filter { project in
            if role == .coordinator {
                return project.status == .active && inbox.academicInvitees[project.id]?.isEmpty == false
            }
            let assigned = project.studentIDs + project.supervisorIDs + project.industryPartnerIDs
            let own = switch role {
            case .student: project.studentIDs.contains(uid)
            case .supervisor: project.supervisorIDs.contains(uid)
            case .industryPartner: project.industryPartnerIDs.contains(uid)
            case .coordinator: false
            }
            return project.status == .active && own && Set(assigned).subtracting([uid]).count > 0
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if loading {
                    UfuqPageLoadingView("Loading meetings…").frame(maxWidth: .infinity)
                } else if failed {
                    Text("Couldn’t load meetings. Check your connection and project access.")
                    Button("Try again") { Task { await load() } }.buttonStyle(UfuqPrimaryButtonStyle())
                } else {
                    if inbox.namesUnavailable {
                        Text("Some participant names couldn’t be loaded. Pull to refresh.")
                            .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                    }
                    if !teamProjects.isEmpty {
                        Button { composingTeam = true } label: {
                            Label(session.role == .coordinator ? "Schedule a meeting" : "Request a meeting", systemImage: "calendar.badge.plus")
                        }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                    } else {
                        Label(session.role == .coordinator
                              ? "An active project with an assigned student or supervisor is required."
                              : "An active project with another assigned participant is needed to request a meeting.",
                              systemImage: "info.circle")
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    if teamFailed {
                        Label("Couldn’t load project team meetings. Check your connection and try again.",
                              systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(UfuqTheme.destructive)
                        Button("Retry team meetings") { Task { await load() } }
                    }
                    TimelineView(.periodic(from: .now, by: 60)) { clock in
                        sections(at: clock.date)
                    }
                }
            }.padding(UfuqTheme.spacing).frame(maxWidth: 650, alignment: .leading).frame(maxWidth: .infinity)
        }
        .foregroundStyle(UfuqTheme.ink)
        .background { WorkspaceBackground() }
        .navigationTitle("Meetings")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: key) {
            loading = true
            visibleCount = 5
            composingTeam = false
            selected = nil
            selectedTeam = nil
            teamMeetings = []
            inbox = .init()
            await load()
        }
        .refreshable { await Task { @MainActor in await load() }.value }
        .sheet(item: $selected) { request in
            if let account = session.account, let role = session.role {
                MeetingDetailSheet(request: request, uid: account.id, role: role, project: inbox.project(request.projectID),
                                   title: inbox.project(request.projectID)?.title ?? "",
                                   participant: participant(request), active: inbox.active(request)) {
                    selected = nil
                    didSave($0)
                }
            }
        }
        .sheet(isPresented: $composingTeam) {
            if let uid = session.account?.id {
                TeamMeetingComposer(projects: teamProjects, uid: uid, names: inbox.names,
                                    academicInvitees: session.role == .coordinator ? inbox.academicInvitees : nil) {
                    composingTeam = false
                    didSave("Invitations sent")
                }
            }
        }
        .sheet(item: $selectedTeam) { meeting in
            if let uid = session.account?.id, let project = inbox.project(meeting.projectID) {
                TeamMeetingDetails(meeting: meeting, project: project, uid: uid, names: inbox.names) {
                    selectedTeam = nil
                    didSave("Meeting updated")
                }
            }
        }
    }

    @ViewBuilder private func sections(at now: Date) -> some View {
        if let uid = session.account?.id, let role = session.role {
            let items = inbox.requests.map(MeetingListItem.request) + teamMeetings.map(MeetingListItem.team)
            let responseItems = items.filter { $0.state(uid: uid, role: role, inbox: inbox, at: now) == .responseNeeded }
            let waitingItems = items.filter { $0.state(uid: uid, role: role, inbox: inbox, at: now) == .waiting }
            let upcomingItems = items.filter { $0.state(uid: uid, role: role, inbox: inbox, at: now) == .confirmed }
            let historyItems = items.filter {
                let state = $0.state(uid: uid, role: role, inbox: inbox, at: now)
                return state != .responseNeeded && state != .waiting && state != .confirmed
            }
            let responses = responseItems.sorted { $0.startsAt < $1.startsAt }
            let waiting = waitingItems.sorted { $0.startsAt < $1.startsAt }
            let upcoming = upcomingItems.sorted { $0.startsAt < $1.startsAt }
            let history = historyItems.sorted { $0.startsAt > $1.startsAt }
            let shown = Set((responses + waiting + upcoming + history).prefix(visibleCount).map(\.id))
            VStack(alignment: .leading, spacing: 20) {
                if items.isEmpty && !teamFailed {
                    ContentUnavailableView("No meetings yet", systemImage: "calendar")
                }
                group("Response needed", responses.filter { shown.contains($0.id) }, now, uid, role)
                group("Waiting for responses", waiting.filter { shown.contains($0.id) }, now, uid, role)
                group("Upcoming", upcoming.filter { shown.contains($0.id) }, now, uid, role, asTimeline: !typeSize.isAccessibilitySize)
                group("History", history.filter { shown.contains($0.id) }, now, uid, role)
                UfuqPaginationControl(visibleCount: $visibleCount, total: items.count, pageSize: 5)
            }
        } else {
            Text("Meeting access is unavailable. Please sign in again.")
                .foregroundStyle(UfuqTheme.destructive)
        }
    }

    @ViewBuilder private func group(_ title: String, _ items: [MeetingListItem], _ now: Date,
                                    _ uid: String, _ role: UserRole, asTimeline: Bool = false) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text(title.uppercased()).font(.caption.bold()).foregroundStyle(UfuqTheme.secondaryText)
                VStack(alignment: .leading, spacing: asTimeline ? 0 : UfuqTheme.contentSpacing) {
                    ForEach(items) { item in
                        if asTimeline {
                            HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
                                VStack(spacing: 2) {
                                    Text(item.startsAt, format: .dateTime.month(.abbreviated))
                                        .font(.caption2.weight(.semibold)).textCase(.uppercase)
                                    Text(item.startsAt, format: .dateTime.day())
                                        .font(.title3.bold()).monospacedDigit()
                                    Text(item.startsAt, format: .dateTime.year())
                                        .font(.caption2).foregroundStyle(UfuqTheme.secondaryText)
                                }
                                .foregroundStyle(UfuqTheme.action)
                                .padding(.vertical, 8)
                                .frame(width: 56)
                                .frame(minHeight: 64, maxHeight: .infinity)
                                .background(UfuqTheme.action.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                                .accessibilityElement(children: .combine)
                                meetingItemCard(item, now, uid, role, compactDate: true)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            if item.id != items.last?.id {
                                Rectangle()
                                    .fill(UfuqTheme.action.opacity(0.25))
                                    .frame(width: 1, height: UfuqTheme.contentSpacing)
                                    .frame(width: 56)
                                    .accessibilityHidden(true)
                            }
                        } else {
                            meetingItemCard(item, now, uid, role)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func meetingItemCard(_ item: MeetingListItem, _ now: Date,
                                              _ uid: String, _ role: UserRole, compactDate: Bool = false) -> some View {
        let state = item.state(uid: uid, role: role, inbox: inbox, at: now)
        switch item {
        case .request(let request):
            meetingCard(participant(request), item: item, state: state,
                        proposed: request.rescheduleStartsAt, teams: request.mode == .teams, compactDate: compactDate) {
                selected = request
            }
        case .team(let meeting):
            if inbox.project(meeting.projectID) != nil {
                meetingCard(meeting.agenda, item: item, state: state,
                            proposed: meeting.rescheduleStartsAt, teams: meeting.mode == .teams, compactDate: compactDate) {
                    selectedTeam = meeting
                }
            }
        }
    }

    private func meetingCard(_ title: String, item: MeetingListItem, state: MeetingListState,
                             proposed: Date?, teams: Bool, compactDate: Bool = false, open: @escaping () -> Void) -> some View {
        let pending = state == .responseNeeded || state == .waiting
        let newTime = pending ? proposed : nil
        let badge = MeetingStateBadge(state: state, rescheduling: newTime != nil)
        return Button(action: open) {
            UfuqGlassCard {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    if !compactDate {
                        Image(systemName: teams ? "video" : "building.columns")
                        .foregroundStyle(badge.tint)
                        .frame(width: 40, height: 40)
                        .background(badge.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel(teams ? "Microsoft Teams" : "On campus")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline).lineLimit(2)
                        if compactDate {
                            Text(item.startsAt, format: .dateTime.weekday(.abbreviated).hour().minute())
                                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                            Label(teams ? "Microsoft Teams" : "On campus", systemImage: teams ? "video" : "building.2")
                                .font(.caption).foregroundStyle(UfuqTheme.action)
                        } else {
                            Text(newTime ?? item.startsAt, format: .dateTime.day().month().year().hour().minute())
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if newTime != nil {
                            Text("New time proposed").font(.caption.bold()).foregroundStyle(badge.tint)
                        } else if !pending && state != .confirmed {
                            badge.font(.caption)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
    }

    private func participant(_ request: MeetingRequest) -> String {
        if session.role == .supervisor { return inbox.names[request.studentID] ?? "Student" }
        return inbox.project(request.projectID)?.supervisorDisplayName(for: request.supervisorID) ?? "Supervisor"
    }

    private func didSave(_ message: String) {
        showSuccess(message)
        Task { await load() }
    }

    private func load() async {
        guard let uid = session.account?.id, let role = session.role else { loading = false; failed = true; return }
        let token = UUID()
        refreshID = token
        let scope = key
        loading = loading || failed
        failed = false
        defer { if refreshID == token { loading = false } }
        do {
            let service = FirebaseMeetingService()
            let projects = try await service.accessibleProjects(uid: uid, role: role, projectID: projectID)
            guard refreshID == token, key == scope, !Task.isCancelled else { return }
            async let team = try? FirebaseTeamMeetingService().load(
                projects: projects, uid: uid, coordinator: role == .coordinator
            )
            let value = try await service.loadInbox(uid: uid, role: role, projects: projects, resolveNames: true)
            let meetings = await team
            guard refreshID == token, key == scope, !Task.isCancelled else { return }
            inbox = value
            teamMeetings = meetings ?? []
            teamFailed = meetings == nil
        } catch {
            guard refreshID == token, key == scope, !Task.isCancelled else { return }
            inbox = .init()
            teamMeetings = []
            failed = true
        }
    }
}

private extension MeetingRequest {
    func badge(at now: Date, active: Bool) -> some View {
        let label = status == .accepted && scheduledBySupervisor == true ? "Scheduled" : status.rawValue.capitalized
        let title = status == .pending && startsAt <= now ? "Expired" :
            !active && isUpcoming(at: now) ? "Inactive" : label
        let color: Color = (title == "Scheduled" || title == "Accepted") ? UfuqTheme.success : title == "Pending" ? UfuqTheme.gold : .secondary
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(color).bold()
        }
    }
}

private struct MeetingParticipantPicker: View {
    let project: Project
    let names: [String: String]
    let candidates: [String]
    @Binding var selected: Set<String>
    @State private var expanded = false
    @State private var initiallySelected: Set<String> = []
    @State private var search = ""
    @State private var limit = 5
    @FocusState private var searching: Bool

    private struct Person: Identifiable {
        let id: String
        let name: String
        let role: String
    }

    private var people: [Person] {
        let students = Set(project.studentIDs)
        let supervisors = Set(project.supervisorIDs)
        return candidates.enumerated().map { index, id in
            let role = students.contains(id) ? "Student" : supervisors.contains(id) ? "Supervisor" : "Industry partner"
            let name = names[id] ?? project.supervisorNames?[id] ?? "\(role) \(index + 1)"
            return Person(id: id, name: name, role: role)
        }
    }

    var body: some View {
        let roster = people
        let invited = roster.filter { selected.contains($0.id) }
        let summary = invited.isEmpty ? "Search participants" : invited.map(\.name).joined(separator: ", ")
        VStack(alignment: .leading, spacing: 0) {
            if expanded {
                HStack(spacing: 8) {
                    UfuqSearchField(title: "Search name or role", text: $search, focus: $searching)
                    Button("Done") {
                        expanded = false
                        search = ""
                        limit = 5
                    }.foregroundStyle(UfuqTheme.action).frame(minHeight: 48)
                }
                .onAppear { searching = true }
                Divider()
                results(roster)
            } else {
                Button {
                    initiallySelected = selected
                    expanded = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "person.2").foregroundStyle(UfuqTheme.secondaryText)
                        Text(roster.isEmpty ? "No eligible participants" : summary)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if invited.count > 1 { Text("\(invited.count)").foregroundStyle(UfuqTheme.action) }
                        Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    .frame(minHeight: 48).contentShape(Rectangle())
                }
                .disabled(roster.isEmpty)
                .accessibilityHint("Opens participant search")
            }
        }
        .padding(.horizontal, 14).glassControl(selected: expanded)
        .onChange(of: search) { limit = 5 }
    }

    @ViewBuilder private func results(_ roster: [Person]) -> some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = query.isEmpty
            ? roster.filter { initiallySelected.contains($0.id) } + roster.filter { !initiallySelected.contains($0.id) }
            : roster.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.role.localizedCaseInsensitiveContains(query)
        }
        let full = selected.count >= MeetingNotifications.maximumInvitees
        Text(full ? "Invite limit reached. Deselect someone to add another person." : "\(selected.count) selected")
            .font(.caption).foregroundStyle(UfuqTheme.secondaryText).padding(.vertical, 6)
        if matches.isEmpty {
            Text("No matching participants").foregroundStyle(UfuqTheme.secondaryText).padding(.bottom, 12)
        }
        ForEach(matches.prefix(limit)) { person in
            let checked = selected.contains(person.id)
            Button {
                if checked { selected.remove(person.id) }
                else if !full { selected.insert(person.id) }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.name).multilineTextAlignment(.leading)
                        Text(person.role).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(checked ? UfuqTheme.action : UfuqTheme.ink.opacity(0.5))
                }.frame(minHeight: 48).contentShape(Rectangle())
            }
            .disabled(full && !checked)
            .accessibilityAddTraits(checked ? .isSelected : [])
        }
        if matches.count > limit {
            Button("Show more") { limit += 5 }.foregroundStyle(UfuqTheme.action).frame(minHeight: 44)
        }
    }
}

struct TeamMeetingComposer: View {
    let projects: [Project]
    let uid: String
    let names: [String: String]
    let academicInvitees: [String: Set<String>]?
    let sent: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthenticatedSession.self) private var session
    @State private var projectID = ""
    @State private var invitees: Set<String> = []
    @State private var startsAt = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var mode = MeetingRequest.Mode.teams
    @State private var agenda = ""
    @State private var link = MeetingLinkInput()
    @State private var saving = false
    @State private var error: String?
    @State private var meetingID = UUID().uuidString

    private var project: Project? { projects.first { $0.id == projectID } }
    private var candidates: [String] {
        guard let project else { return [] }
        var seen: Set<String> = [uid]
        if let academicInvitees {
            let eligible = academicInvitees[project.id] ?? []
            return (project.studentIDs + project.supervisorIDs).filter { eligible.contains($0) && seen.insert($0).inserted }
        }
        return (project.studentIDs + project.supervisorIDs + project.industryPartnerIDs)
            .filter { seen.insert($0).inserted }
    }
    private var scheduling: Bool { academicInvitees != nil }
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pickingDate = false
    @State private var pickingTime = false

    var body: some View {
        VStack(spacing: 0) {
            let header = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(ZStackLayout())
            header {
                Text(scheduling ? "Schedule a meeting" : "Request a meeting")
                    .font(.headline).multilineTextAlignment(.center)
                    .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 64).accessibilityAddTraits(.isHeader)
                Button("Cancel") { dismiss() }
                    .font(.body.weight(.medium)).foregroundStyle(UfuqTheme.ink.opacity(0.85))
                    .frame(minHeight: 44).frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(saving)
            }.padding(.horizontal, 20).padding(.top, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let project {
                        field("Project") {
                            if session.role == .student {
                                value(project.title, "folder", multiline: true)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("Project, \(project.title)")
                            } else {
                                Menu {
                                    ForEach(projects) { item in
                                        Button(item.title) {
                                            if projectID != item.id { projectID = item.id }
                                        }
                                    }
                                } label: { value(project.title, "folder", menu: true) }
                            }
                        }
                        field("Invite participants") {
                            MeetingParticipantPicker(project: project, names: names, candidates: candidates,
                                                     selected: $invitees)
                                .id(project.id)
                            Text("Invite up to \(MeetingNotifications.maximumInvitees) people. Each invitee responds separately.")
                                .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                        }
                        dateAndTime
                        if startsAt <= .now {
                            Text("Choose a future date and time.").font(.footnote).foregroundStyle(UfuqTheme.destructive)
                        }
                        field("Where") { location }
                        if mode == .teams { MeetingLinkField(input: $link) }
                        VStack(spacing: 8) {
                            UfuqTextArea(label: "Agenda", prompt: "What would you like to discuss?",
                                         text: $agenda, focus: $typing)
                            MeetingCounter(text: agenda)
                            if invitees.isEmpty || MeetingRequest.validated(agenda) == nil {
                                Text(invitees.isEmpty ? "Select at least one participant." :
                                     agenda.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                     ? "Enter a meeting agenda." : "Shorten the agenda to \(MeetingRequest.limit) characters.")
                                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if let error {
                            Text(error)
                                .foregroundStyle(UfuqTheme.destructive)
                        }
                    }
                }.padding(20).disabled(saving)
            }
            .scrollDismissesKeyboard(.interactively)
            Divider()
            Button(saving ? "Saving…" : (scheduling ? "Schedule meeting" : "Send request")) {
                Task { await send() }
            }
            .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
            .disabled(saving || (mode == .teams && link.invalid) || invitees.isEmpty || MeetingRequest.validated(agenda) == nil || startsAt <= .now)
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.background.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
        .onChange(of: projectID, initial: true) {
            if projectID.isEmpty { projectID = projects.first?.id ?? "" }
            invitees.removeAll()
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.subheadline.bold())
            content().buttonStyle(.plain)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func value(_ title: String, _ icon: String, menu: Bool = false, multiline: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(UfuqTheme.secondaryText).accessibilityHidden(true)
            Text(title).font(.body).multilineTextAlignment(.leading)
                .lineLimit(menu || multiline ? 2 : 1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if menu { Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(UfuqTheme.secondaryText) }
        }
        .foregroundStyle(UfuqTheme.ink)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 48)
        .glassControl()
    }

    private func pickerSheet(_ title: String, presented: Binding<Bool>,
                             @ViewBuilder picker: () -> some View) -> some View {
        NavigationStack {
            ScrollView {
                picker().frame(maxWidth: .infinity).padding(.horizontal)
            }
            .background { WorkspaceBackground() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { presented.wrappedValue = false }
                }
            }
        }
        .tint(UfuqTheme.action)
    }

    private var dateAndTime: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            field("Date") {
                Button { typing = false; pickingDate = true } label: {
                    value(startsAt.formatted(.dateTime.day().month().year()), "calendar")
                }
                .sheet(isPresented: $pickingDate) {
                    pickerSheet("Meeting date", presented: $pickingDate) {
                        DatePicker("Date", selection: $startsAt, in: Calendar.current.startOfDay(for: .now)...,
                                   displayedComponents: .date)
                            .datePickerStyle(.graphical).labelsHidden()
                    }
                    .presentationDetents([.large])
                }
            }
            field("Time") {
                Button { typing = false; pickingTime = true } label: {
                    value(startsAt.formatted(date: .omitted, time: .shortened), "clock")
                }
                .sheet(isPresented: $pickingTime) {
                    pickerSheet("Meeting time", presented: $pickingTime) {
                        DatePicker("Time", selection: $startsAt, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel).labelsHidden()
                    }
                    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(320), .large])
                }
            }
        }
    }

    private var location: some View {
        HStack(spacing: 4) {
            ForEach(MeetingRequest.Mode.allCases, id: \.self) { option in
                let selected = mode == option
                Button {
                    mode = option
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: option == .teams ? "video" : "briefcase")
                        Text(option == .teams ? "Microsoft Teams" : "On campus")
                    }
                    .font(.subheadline.bold()).minimumScaleFactor(0.85)
                    .foregroundStyle(selected ? UfuqTheme.onAction : UfuqTheme.ink.opacity(0.85))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? UfuqTheme.action : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }.accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(4).ufuqGlass(radius: UfuqTheme.controlRadius)
    }

    private func send() async {
        guard let project, !saving, invitees.isSubset(of: Set(candidates)) else { return }
        typing = false
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await FirebaseTeamMeetingService().create(
                id: meetingID, project: project, organizerID: uid, invitees: invitees,
                startsAt: startsAt, mode: mode, agenda: agenda,
                teamsLink: mode == .teams ? link.value : "",
                coordinator: academicInvitees != nil
            )
            sent()
        } catch {
            self.error = (error as? MeetingNotifications.ServiceError)?.localizedDescription
                ?? "Couldn’t send invitations. Check your project access and connection, then try again."
        }
    }
}

private extension View {
    func meetingField() -> some View {
        ufuqGlass(radius: UfuqTheme.controlRadius)
            .contentShape(Rectangle())
    }
}

private struct MeetingCounter: View {
    let text: String
    var body: some View {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        Text("\(count.formatted()) / \(MeetingRequest.limit.formatted())")
            .font(.caption).foregroundStyle(count > MeetingRequest.limit ? UfuqTheme.destructive : UfuqTheme.ink.opacity(0.7))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct MeetingLinkInput {
    var text = ""
    var value: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var invalid: Bool { !value.isEmpty && MeetingRequest.teamsURL(value) == nil }
}

private struct MeetingLinkField: View {
    @Binding var input: MeetingLinkInput

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Teams link (optional)").font(.subheadline.bold())
            TextField("Paste the meeting link", text: $input.text)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .padding(14).meetingField()
            if input.invalid {
                Text("Enter a Teams meeting link from teams.microsoft.com or teams.live.com.")
                    .font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
        }
    }
}

struct MeetingSummary<Status: View>: View {
    var userID: String? = nil
    let name: String
    let project: String
    let startsAt: Date
    let mode: MeetingRequest.Mode
    let agenda: String
    var group = false
    @ViewBuilder let status: () -> Status

    var body: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            if group {
                Image(systemName: "person.2.fill")
                    .font(.headline.bold()).foregroundStyle(UfuqTheme.action)
                    .frame(width: 52, height: 52).background(UfuqTheme.action.opacity(0.15), in: Circle())
                    .accessibilityHidden(true)
            } else {
                UserAvatar(userID: userID, name: name, size: 52)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                status()
            }
        }
        UfuqGlassCard {
            DirectoryDetailRow("Project", project, symbol: "folder")
            Divider()
            DirectoryDetailRow("Date and time", startsAt.formatted(date: .complete, time: .shortened), symbol: "calendar")
            Divider()
            DirectoryDetailRow("Location", mode == .teams ? "Microsoft Teams" : "On campus",
                               symbol: mode == .teams ? "video" : "building.2")
            Divider()
            DirectoryDetailRow("Agenda", agenda, symbol: "text.alignleft")
        }
    }
}

private struct MeetingDetailSheet: View {
    let request: MeetingRequest
    let uid: String
    let role: UserRole
    let project: Project?
    let title: String
    let participant: String
    let active: Bool
    let done: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reply = ""
    @State private var saving = false
    @State private var failed = false
    @State private var cancelling = false
    @FocusState private var typing: Bool

    @State private var link = MeetingLinkInput()
    @Environment(\.openURL) private var openURL
    @State private var openFailed = false
    @State private var proposedStartsAt = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now

    private var canReview: Bool {
        active && request.canChange(to: .accepted, uid: uid, role: role, at: .now)
    }
    private var canProposeReschedule: Bool {
        active && request.canProposeReschedule(uid: uid, role: role, at: .now)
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
                    MeetingSummary(userID: request.studentID == uid ? request.supervisorID : request.studentID, name: participant, project: title, startsAt: request.startsAt,
                                   mode: request.mode, agenda: request.agenda) { statusBanner }
                    if let project {
                        MeetingAttendanceView(meeting: .individual(request), project: project,
                                              names: [request.studentID: participant])
                    }
                    if let proposed = request.rescheduleStartsAt {
                        ProposedMeetingTimeCard(date: proposed, message:
                            request.canRespondToReschedule(uid: uid, at: .now)
                                ? "Declining keeps your current meeting time."
                                : "Waiting for the other participant to respond.")
                    } else if canProposeReschedule {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("PROPOSE A NEW TIME").font(.footnote.bold()).foregroundStyle(UfuqTheme.secondaryText)
                            DatePicker("New time", selection: $proposedStartsAt, in: Date()...)
                                .datePickerStyle(.compact)
                        }
                    }
                    if let response = request.reply { section("Supervisor note", response) }
                    if canReview {
                        if request.mode == .teams { MeetingLinkField(input: $link) }
                        VStack(spacing: 8) {
                            UfuqTextArea(label: "Reply", prompt: "Add meeting details or suggest another time",
                                         text: $reply, focus: $typing, optional: true)
                            MeetingCounter(text: reply)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20).disabled(saving)
            }.scrollDismissesKeyboard(.interactively)
            actions
        }
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.background.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
    }

    private var statusBanner: some View {
        let pending = request.status == .pending && active && request.startsAt > .now
        let tint: Color = pending ? UfuqTheme.gold : request.status == .accepted && active ? UfuqTheme.success : .secondary
        return VStack(alignment: .leading, spacing: 2) {
            request.badge(at: .now, active: active)
            if pending {
                Text(role == .student ? "Waiting for \(participant) to confirm" : "Waiting for your decision")
                    .font(.footnote).padding(.leading, 13)
            }
        }
        .foregroundStyle(tint)
    }

    private func section(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label.uppercased()).font(.footnote.bold()).foregroundStyle(UfuqTheme.secondaryText)
            Text(text).font(.body).textSelection(.enabled)
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if failed { Text("Couldn’t update. Refresh meetings and try again.").foregroundStyle(UfuqTheme.destructive) }
            if saving { ProgressView() }
            if canReview {
                Button("Accept") { Task { await change(.accepted) } }
                    .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                    .disabled(link.invalid)
                Button("Decline", role: .destructive) { Task { await change(.declined) } }
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else if active && request.mode == .teams &&
                        (request.status == .accepted || (request.status == .pending && request.startsAt > .now)) {
                joinButton
            }
            if request.canRespondToReschedule(uid: uid, at: .now) {
                Button("Accept new time") { Task { await respondToReschedule(.accepted) } }
                    .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                Button("Decline proposed time", role: .destructive) {
                    Task { await respondToReschedule(.declined) }
                }.frame(maxWidth: .infinity, minHeight: 44)
            } else if canProposeReschedule {
                Button("Propose new time") { Task { await proposeReschedule() } }
                    .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                    .disabled(proposedStartsAt <= .now || proposedStartsAt == request.startsAt)
            }
            if active && request.canChange(to: .cancelled, uid: uid, role: role, at: .now) {
                Button("Cancel meeting", role: .destructive) { cancelling = true }
                    .font(.headline).foregroundStyle(UfuqTheme.destructive).frame(minHeight: 44)
                    .ufuqConfirmation("Cancel this meeting?", isPresented: $cancelling, cancelTitle: "Keep meeting") {
                        Button("Cancel meeting", role: .destructive) { Task { await change(.cancelled) } }
                    }
            }
        }.disabled(saving).padding(.horizontal, 20).padding(.top, 12)
        .frame(maxWidth: .infinity).overlay(alignment: .top) { Divider() }
    }

    private var joinButton: some View {
        let url = request.status == .accepted ? MeetingRequest.teamsURL(request.teamsLink) : nil
        return VStack(spacing: 6) {
            Button {
                if let url { openURL(url) { opened in openFailed = !opened } }
            } label: {
                Label("Join on Teams", systemImage: "video")
            }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule()).disabled(url == nil)
            if request.status == .pending {
                Text("Available once \(participant) confirms")
            } else if url == nil {
                Text("No Teams link was provided.")
            } else if openFailed {
                Text("Couldn’t open Teams. Try again.")
            }
        }.font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
    }

    private func change(_ status: MeetingRequest.Status) async {
        guard !saving else { return }
        saving = true
        typing = false
        failed = false
        defer { saving = false }
        do {
            try await FirebaseMeetingService().change(request, to: status, reply: reply, teamsLink: link.value, uid: uid, role: role)
            done("Meeting \(status.rawValue)")
        } catch { failed = true }
    }

    private func proposeReschedule() async {
        guard !saving else { return }
        saving = true
        failed = false
        defer { saving = false }
        do {
            try await FirebaseMeetingService().proposeReschedule(request, startsAt: proposedStartsAt,
                                                                 uid: uid, role: role)
            done("New meeting time proposed")
        } catch { failed = true }
    }

    private func respondToReschedule(_ response: MeetingRequest.RescheduleResponse) async {
        guard !saving else { return }
        saving = true
        failed = false
        defer { saving = false }
        do {
            try await FirebaseMeetingService().respondToReschedule(request, uid: uid, response: response)
            done(response == .accepted ? "Meeting rescheduled" : "Original meeting time kept")
        } catch { failed = true }
    }
}
