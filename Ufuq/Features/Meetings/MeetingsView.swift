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
        inbox.projects.filter { $0.status == .active && !$0.supervisorIDs.isEmpty }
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
                    if session.role == .student {
                        if available.isEmpty {
                            Label("Requests need an active project with an assigned supervisor.", systemImage: "info.circle")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            Button { composing = true } label: {
                                Label("Request a meeting", systemImage: "calendar.badge.plus")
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
            if let account = session.account, session.role == .student {
                MeetingRequestSheet(projects: available, studentID: account.id) {
                    composing = false
                    didSave("Request sent")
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
        let title = status == .pending && startsAt <= now ? "Expired" :
            !active && isUpcoming(at: now) ? "Inactive" : status.rawValue.capitalized
        let color: Color = title == "Accepted" ? .green : title == "Pending" ? UfuqTheme.gold : .secondary
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(color).bold()
        }
    }
}

private struct MeetingRequestSheet: View {
    let projects: [Project]
    let studentID: String
    let sent: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var projectID = ""
    @State private var supervisorID = ""
    @State private var startsAt = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    @State private var mode = MeetingRequest.Mode.teams
    @State private var agenda = ""
    @State private var saving = false
    @State private var failed = false
    @State private var id = UUID().uuidString
    @FocusState private var typing: Bool

    private var project: Project? { projects.first { $0.id == projectID } ?? projects.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let project {
                        if projects.count > 1 {
                            Picker("Project", selection: $projectID) {
                                ForEach(projects) { Text($0.title).tag($0.id) }
                            }.pickerStyle(.menu)
                        } else { Text(project.title).font(.headline) }
                        Picker("Supervisor", selection: $supervisorID) {
                            ForEach(Array(project.supervisorIDs.enumerated()), id: \.element) { index, uid in
                                Text(project.supervisorDisplayName(for: uid) ?? "Supervisor \(index + 1)").tag(uid)
                            }
                        }.pickerStyle(.menu)
                        DatePicker("Proposed time", selection: $startsAt, in: Date()...,
                                   displayedComponents: [.date, .hourAndMinute])
                        Picker("Meeting format", selection: $mode) {
                            Text("Microsoft Teams").tag(MeetingRequest.Mode.teams)
                            Text("On campus").tag(MeetingRequest.Mode.campus)
                        }.pickerStyle(.segmented)
                        UfuqTextArea(label: "What would you like to discuss?", prompt: "Add a short agenda",
                                     text: $agenda, focus: $typing)
                        MeetingCounter(text: agenda)
                        if failed {
                            Text("Couldn’t send. Check the time, assignment and connection, then retry.")
                                .foregroundStyle(UfuqTheme.destructive)
                        }
                    }
                }.padding(UfuqTheme.spacing).disabled(saving)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                Button(saving ? "Sending…" : "Send request") { Task { await send() } }
                    .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule()).padding()
                    .disabled(saving || supervisorID.isEmpty || MeetingRequest.validated(agenda) == nil || startsAt <= .now)
            }
            .background { WorkspaceBackground() }
            .navigationTitle("Request a meeting").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) } }
            .onChange(of: projectID, initial: true) {
                if projectID.isEmpty { projectID = projects.first?.id ?? "" }
                supervisorID = project?.supervisorIDs.first ?? ""
            }
        }.interactiveDismissDisabled(saving)
    }

    private func send() async {
        guard let project, !saving else { return }
        saving = true
        failed = false
        typing = false
        defer { saving = false }
        do {
            try await FirebaseMeetingService().send(id: id, project: project, student: studentID, supervisor: supervisorID,
                                                    startsAt: startsAt, mode: mode, agenda: agenda)
            sent()
        } catch { failed = true }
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(participant).font(.title2.bold())
                    Text(title).foregroundStyle(.secondary)
                    Label(request.startsAt.formatted(date: .long, time: .shortened), systemImage: "calendar")
                    Label(request.modeTitle, systemImage: request.mode == .teams ? "video" : "building.2")
                    request.badge(at: .now, active: active)
                    Divider()
                    Text("Agenda").font(.headline)
                    Text(request.agenda).textSelection(.enabled)
                    if let response = request.reply {
                        Text("Supervisor note").font(.headline)
                        Text(response).textSelection(.enabled)
                    }
                    if active && request.canChange(to: .accepted, uid: uid, role: role, at: .now) {
                        UfuqTextArea(label: "Reply", prompt: "Add meeting details or suggest another time",
                                     text: $reply, focus: $typing, optional: true)
                        MeetingCounter(text: reply)
                        Button("Accept") { Task { await change(.accepted) } }
                            .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                        Button("Decline", role: .destructive) { Task { await change(.declined) } }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    } else if active && request.canChange(to: .cancelled, uid: uid, role: role, at: .now) {
                        Button("Cancel meeting", role: .destructive) { cancelling = true }.frame(minHeight: 44)
                            .confirmationDialog("Cancel this meeting?", isPresented: $cancelling, titleVisibility: .visible) {
                                Button("Cancel meeting", role: .destructive) { Task { await change(.cancelled) } }
                            }
                    }
                    if saving { ProgressView() }
                    if failed { Text("Couldn’t update. Refresh meetings and try again.").foregroundStyle(UfuqTheme.destructive) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding().disabled(saving)
            }.background { WorkspaceBackground() }
            .navigationTitle("Meeting details").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(saving) } }
        }.interactiveDismissDisabled(saving)
    }

    private func change(_ status: MeetingRequest.Status) async {
        guard !saving else { return }
        saving = true
        typing = false
        failed = false
        defer { saving = false }
        do {
            try await FirebaseMeetingService().change(request, to: status, reply: reply, uid: uid, role: role)
            done("Meeting \(status.rawValue)")
        } catch { failed = true }
    }
}
