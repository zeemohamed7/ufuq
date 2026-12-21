import SwiftUI
import UfuqModels

struct MeetingsView: View {
    var projectID: String?
    @Environment(AuthenticatedSession.self) private var session
    @State private var inbox = FirebaseMeetingService.Inbox()
    @State private var loading = true
    @State private var failed = false
    @State private var composing = false
    @State private var selected: MeetingRequest?
    @State private var confirmation: String?
    @State private var refreshID = UUID()

    private var key: String {
        "\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")/\(projectID ?? "")"
    }

    private var available: [Project] {
        guard let uid = session.account?.id else { return [] }
        return inbox.projects.filter { project in
            guard project.status == .active else { return false }
            if session.role == .supervisor {
                return project.supervisorIDs.contains(uid) && !project.studentIDs.isEmpty
            }
            return project.studentIDs.contains(uid) && !project.supervisorIDs.isEmpty
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Meetings").font(.title.bold()).accessibilityAddTraits(.isHeader)
                if let projectID, let project = inbox.project(projectID) {
                    Text(project.title).foregroundStyle(.secondary)
                }
                if let confirmation {
                    Label(confirmation, systemImage: "checkmark.circle").foregroundStyle(.green)
                }
                if loading {
                    ProgressView("Loading meetings…").frame(maxWidth: .infinity)
                } else if failed {
                    Text("Couldn’t load meetings. Check your connection and project access.")
                    Button("Try again") { Task { await load() } }.buttonStyle(UfuqPrimaryButtonStyle())
                } else {
                    if session.role == .student || session.role == .supervisor {
                        if available.isEmpty {
                            Label(session.role == .supervisor ? "Scheduling requires an active project with an assigned student." : "Requests need an active project with an assigned supervisor.", systemImage: "info.circle")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            Button { composing = true } label: {
                                Label(session.role == .supervisor ? "Schedule a meeting" : "Request a meeting", systemImage: "calendar.badge.plus")
                            }.buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                        }
                    }
                    TimelineView(.periodic(from: .now, by: 60)) { clock in
                        sections(at: clock.date)
                    }
                }
            }.padding(UfuqTheme.spacing).frame(maxWidth: 650, alignment: .leading).frame(maxWidth: .infinity)
        }
        .foregroundStyle(UfuqTheme.ink)
        .background { WorkspaceBackground() }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: key) {
            composing = false
            selected = nil
            confirmation = nil
            inbox = .init()
            await load()
        }
        .refreshable { await load() }
        .task(id: confirmation) {
            guard confirmation != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { confirmation = nil }
        }
        .sheet(isPresented: $composing) {
            if let account = session.account, let role = session.role, role == .student || role == .supervisor {
                MeetingRequestSheet(projects: available, uid: account.id, role: role, names: inbox.names) {
                    composing = false
                    didSave(role == .supervisor ? "Meeting scheduled" : "Request sent")
                }
            }
        }
        .sheet(item: $selected) { request in
            if let account = session.account, let role = session.role {
                MeetingDetailSheet(request: request, uid: account.id, role: role,
                                   title: inbox.project(request.projectID)?.title ?? "",
                                   participant: participant(request), active: inbox.active(request)) {
                    selected = nil
                    didSave($0)
                }
            }
        }
    }

    @ViewBuilder private func sections(at now: Date) -> some View {
        let upcoming = inbox.upcoming(at: now)
        let history = inbox.requests.filter { !inbox.active($0) || !$0.isUpcoming(at: now) }
        VStack(alignment: .leading, spacing: 20) {
            if inbox.requests.isEmpty {
                ContentUnavailableView("No meetings yet", systemImage: "calendar")
            }
            group("Pending", upcoming.filter { $0.status == .pending }, now)
            group("Upcoming", upcoming.filter { $0.status == .accepted }, now)
            group("History", Array(history.reversed()), now)
        }
    }

    @ViewBuilder private func group(_ title: String, _ items: [MeetingRequest], _ now: Date) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title.uppercased()).font(.caption.bold()).foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach(items, id: \.pathKey) { item in
                        if item.pathKey != items.first?.pathKey { Divider() }
                        Button { selected = item } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(participant(item)).font(.headline)
                                    if projectID == nil { Text(inbox.project(item.projectID)?.title ?? "").font(.subheadline) }
                                    Text(item.startsAt, format: .dateTime.day().month().year().hour().minute())
                                        .font(.subheadline.weight(.medium))
                                    HStack {
                                        item.badge(at: now, active: inbox.active(item))
                                        Text("· \(item.modeTitle)").foregroundStyle(.secondary)
                                    }.font(.footnote)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
                            }.padding(.vertical, 14).contentShape(Rectangle())
                        }.buttonStyle(.plain).multilineTextAlignment(.leading)
                    }
                }.padding(.horizontal, 16).background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    private func participant(_ request: MeetingRequest) -> String {
        if session.role == .supervisor { return inbox.names[request.studentID] ?? "Student" }
        return inbox.project(request.projectID)?.supervisorDisplayName(for: request.supervisorID) ?? "Supervisor"
    }

    private func didSave(_ message: String) {
        confirmation = message
        Task { await load() }
    }

    private func load() async {
        guard let uid = session.account?.id, let role = session.role else { loading = false; failed = true; return }
        let token = UUID()
        refreshID = token
        loading = true
        failed = false
        do {
            let value = try await FirebaseMeetingService().load(uid: uid, role: role, projectID: projectID)
            guard refreshID == token, !Task.isCancelled else { return }
            inbox = value
        } catch {
            guard refreshID == token, !Task.isCancelled else { return }
            inbox = .init()
            failed = true
        }
        loading = false
    }
}

private extension MeetingRequest {
    var pathKey: String { "\(projectID)/\(id)" }
    var modeTitle: String { mode == .teams ? "Microsoft Teams" : "On campus" }

    func badge(at now: Date, active: Bool) -> some View {
        let label = status == .accepted && scheduledBySupervisor == true ? "Scheduled" : status.rawValue.capitalized
        let title = status == .pending && startsAt <= now ? "Expired" :
            !active && isUpcoming(at: now) ? "Inactive" : label
        let color: Color = (title == "Scheduled" || title == "Accepted") ? .green : title == "Pending" ? UfuqTheme.gold : .secondary
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(color).bold()
        }
    }
}

private struct MeetingRequestSheet: View {
    let projects: [Project]
    let uid: String
    let role: UserRole
    let names: [String: String]
    private var scheduling: Bool { role == .supervisor }
    let sent: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var projectID = ""
    @State private var participantID = ""
    @State private var startsAt = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    @State private var mode = MeetingRequest.Mode.teams
    @State private var agenda = ""
    @State private var link = MeetingLinkInput()
    @State private var saving = false
    @State private var failed = false
    @State private var id = UUID().uuidString
    @FocusState private var typing: Bool

    private var project: Project? { projects.first { $0.id == projectID } ?? projects.first }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pickingDate = false
    @State private var pickingTime = false

    private var participants: [String] {
        guard let project else { return [] }
        return scheduling ? project.studentIDs : project.supervisorIDs
    }

    private func name(_ id: String) -> String {
        let number = (participants.firstIndex(of: id) ?? 0) + 1
        if scheduling { return names[id] ?? "Student \(number)" }
        return project?.supervisorDisplayName(for: id) ?? "Supervisor \(number)"
    }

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
                            Menu {
                                ForEach(projects) { item in
                                    Button(item.title) {
                                        if projectID != item.id { projectID = item.id }
                                    }
                                }
                            } label: { value(project.title, "folder", menu: true) }
                        }
                        field("With") {
                            Menu {
                                ForEach(participants, id: \.self) { id in
                                    Button(name(id)) { participantID = id }
                                }
                            } label: { value(name(participantID), "person", menu: true) }
                        }
                        dateAndTime
                        if startsAt <= .now {
                            Text("Choose a future date and time.").font(.footnote).foregroundStyle(UfuqTheme.destructive)
                        }
                        field("Where") { location }
                        if scheduling && mode == .teams { MeetingLinkField(input: $link) }
                        VStack(spacing: 8) {
                            UfuqTextArea(label: "Agenda", prompt: "What would you like to discuss?",
                                         text: $agenda, focus: $typing)
                            MeetingCounter(text: agenda)
                        }
                        if failed {
                            Text("Couldn’t send. Check the time, assignment and connection, then retry.")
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
            .disabled(saving || (mode == .teams && link.invalid) || !participants.contains(participantID) || MeetingRequest.validated(agenda) == nil || startsAt <= .now)
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.background.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
        .onChange(of: projectID, initial: true) {
            if projectID.isEmpty { projectID = projects.first?.id ?? "" }
            participantID = participants.first ?? ""
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.subheadline.bold())
            content().buttonStyle(.plain)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func value(_ title: String, _ icon: String, menu: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.body).multilineTextAlignment(.leading)
                .lineLimit(menu ? 2 : 1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if menu { Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary) }
        }
        .foregroundStyle(UfuqTheme.ink)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 48)
        .meetingField()
    }

    private var dateAndTime: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            field("Date") {
                Button { typing = false; pickingDate = true } label: {
                    value(startsAt.formatted(.dateTime.day().month().year()), "calendar")
                }
                .popover(isPresented: $pickingDate) {
                    DatePicker("Date", selection: $startsAt, in: Calendar.current.startOfDay(for: .now)...,
                               displayedComponents: .date)
                        .datePickerStyle(.graphical).padding().presentationCompactAdaptation(.popover)
                }
            }
            field("Time") {
                Button { typing = false; pickingTime = true } label: {
                    value(startsAt.formatted(date: .omitted, time: .shortened), "clock")
                }
                .popover(isPresented: $pickingTime) {
                    DatePicker("Time", selection: $startsAt, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden().presentationCompactAdaptation(.popover)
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
        }.padding(4).meetingField()
    }

    private func send() async {
        guard let project, !saving else { return }
        saving = true
        failed = false
        typing = false
        defer { saving = false }
        do {
            try await FirebaseMeetingService().send(id: id, project: project, uid: uid, role: role, participant: participantID,
                                                    startsAt: startsAt, mode: mode, agenda: agenda, teamsLink: link.value)
            sent()
        } catch { failed = true }
    }
}

private extension View {
    func meetingField() -> some View {
        let shape = RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
        return background(UfuqTheme.surface.opacity(0.65), in: shape)
            .overlay { shape.strokeBorder(UfuqTheme.ink.opacity(0.4)).allowsHitTesting(false) }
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

private struct MeetingDetailSheet: View {
    let request: MeetingRequest
    let uid: String
    let role: UserRole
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

    private var initials: String {
        participant.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    private var canReview: Bool {
        active && request.canChange(to: .accepted, uid: uid, role: role, at: .now)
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
                    identity
                    schedule
                    statusBanner
                    section("Agenda", request.agenda)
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

    private var identity: some View {
        HStack(spacing: 14) {
            Text(initials).font(.headline).foregroundStyle(UfuqTheme.action)
                .frame(width: 52, height: 52).background(UfuqTheme.accent.opacity(0.24), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(participant).font(.title2.bold())
                Text(title).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var schedule: some View {
        HStack(spacing: 16) {
            VStack(spacing: 0) {
                Text(request.startsAt, format: .dateTime.month(.abbreviated))
                    .textCase(.uppercase).font(.footnote.bold()).foregroundStyle(UfuqTheme.action)
                Text(request.startsAt, format: .dateTime.day()).font(.title.bold())
            }
            .frame(minWidth: 68, minHeight: 68)
            .background(UfuqTheme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(UfuqTheme.action.opacity(0.3)) }
            VStack(alignment: .leading, spacing: 7) {
                Text("\(request.startsAt.formatted(.dateTime.weekday(.abbreviated))) · \(request.startsAt.formatted(date: .omitted, time: .shortened))")
                    .font(.title3.bold())
                HStack {
                    Image(systemName: request.mode == .teams ? "video" : "building.2").foregroundStyle(.mint)
                    Text(request.modeTitle).foregroundStyle(.secondary)
                }.font(.subheadline.weight(.medium))
            }
        }.accessibilityElement(children: .combine)
    }

    private var statusBanner: some View {
        let pending = request.status == .pending && active && request.startsAt > .now
        let tint: Color = pending ? UfuqTheme.gold : request.status == .accepted && active ? .green : .secondary
        return VStack(alignment: .leading, spacing: 2) {
            request.badge(at: .now, active: active)
            if pending {
                Text(role == .student ? "Waiting for \(participant) to confirm" : "Waiting for your decision")
                    .font(.footnote).padding(.leading, 13)
            }
        }
        .foregroundStyle(tint).padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.4)) }
    }

    private func section(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label.uppercased()).font(.footnote.bold()).foregroundStyle(.secondary)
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
            if active && request.canChange(to: .cancelled, uid: uid, role: role, at: .now) {
                Button("Cancel meeting", role: .destructive) { cancelling = true }
                    .font(.headline).foregroundStyle(UfuqTheme.destructive).frame(minHeight: 44)
                    .confirmationDialog("Cancel this meeting?", isPresented: $cancelling, titleVisibility: .visible) {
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
        }.font(.footnote).foregroundStyle(.secondary)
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
}
