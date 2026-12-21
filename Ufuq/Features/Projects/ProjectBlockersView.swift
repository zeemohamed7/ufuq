import SwiftUI
import UfuqModels

struct ProjectBlockersView: View {
    let projectID: String
    var studentID: String?
    @Environment(AuthenticatedSession.self) private var session
    @State private var project: Project?
    @State private var reports: [ProjectBlocker] = []
    @State private var names: [String: String] = [:]
    @State private var draft = ""
    @State private var reportID = UUID().uuidString
    @State private var selected: ProjectBlocker?
    @State private var confirmResolution = false
    @Environment(\.colorScheme) private var scheme
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @State private var confirmation: String?
    @State private var note = ""
    @FocusState private var editingNote: Bool
    @FocusState private var typing: Bool

    private var service: FirebaseProjectBlockerService { .init(projectID: projectID) }
    private var isStudent: Bool { session.role == .student }
    private var key: String {
        "\(projectID)/\(studentID ?? "")/\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")"
    }

    private var canReport: Bool { isStudent && project?.status == .active }
    private var amber: Color { scheme == .dark ? UfuqTheme.gold : Color(red: 0.57, green: 0.33, blue: 0) }
    private var green: Color { scheme == .dark ? .mint : Color(red: 0.03, green: 0.42, blue: 0.23) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isStudent && (project == nil || canReport)
                             ? "Report a blocker" : "Project blockers")
                            .font(.title.bold()).accessibilityAddTraits(.isHeader)
                        if let project {
                            Text(project.title).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.id("heading")
                    if let confirmation {
                        Label(confirmation, systemImage: "checkmark")
                            .font(.subheadline.bold()).foregroundStyle(green)
                            .padding(.horizontal, 16).padding(.vertical, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(green.opacity(0.5)) }
                    }
                    if let project {
                        if canReport {
                            form(project)
                        } else if project.status != .active {
                            Label("Project closed · Read only", systemImage: "lock")
                        }
                    }
                    if let error, selected == nil {
                        Text(error).foregroundStyle(UfuqTheme.destructive)
                        if project == nil {
                            Button("Try again") { Task { await load() } }.frame(minHeight: 44)
                        }
                    }
                    if loading && reports.isEmpty {
                        ProgressView("Loading reports…").frame(maxWidth: .infinity)
                    } else if project != nil {
                        history
                    }
                }
                .padding(.horizontal, UfuqTheme.spacing).padding(.vertical, 12)
                .frame(maxWidth: 650, alignment: .leading).frame(maxWidth: .infinity)
            }
            .onChange(of: confirmation) {
                if confirmation != nil { proxy.scrollTo("heading", anchor: .top) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if canReport {
                Button(saving ? "Sending…" : "Send report") { Task { await save() } }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .clipShape(Capsule())
                    .disabled(loading || saving || ProjectBlocker.validatedText(draft) == nil)
                    .frame(maxWidth: 610)
                    .padding(.horizontal, UfuqTheme.spacing).padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(UfuqTheme.background)
                    .overlay(alignment: .top) { Divider() }
            }
        }
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: confirmation) {
            guard confirmation != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { confirmation = nil }
        }
        .task(id: key) {
            project = nil
            reports = []
            names = [:]
            draft = ""
            selected = nil
            confirmation = nil
            reportID = UUID().uuidString
            await load()
        }
        .refreshable { if !saving && !loading { await load() } }
        .sheet(item: $selected) { report in
            details(report)
        }
    }

    private func form(_ project: Project) -> some View {
        let count = draft.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        let privacy = switch project.supervisorIDs.count {
        case 0: "Your supervisor can see this once assigned."
        case 1: "Only you and your supervisor can see this."
        default: "Only you and your supervisors can see this."
        }
        return VStack(alignment: .leading, spacing: 9) {
            UfuqTextArea(label: "What’s blocking you?", prompt: "Describe the issue and the help you need",
                         text: $draft, focus: $typing)
                .disabled(saving)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "lock").accessibilityHidden(true)
                Text(privacy).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("\(count.formatted()) / \(ProjectBlocker.limit.formatted())")
                    .monospacedDigit().fixedSize()
                    .foregroundStyle(count > ProjectBlocker.limit ? UfuqTheme.destructive :
                                      count >= 1800 ? amber : UfuqTheme.ink.opacity(0.72))
            }.font(.caption).foregroundStyle(UfuqTheme.ink.opacity(0.72))
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isStudent ? "My reports" : "Reported blockers")
                .textCase(.uppercase).font(.footnote.bold()).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if reports.isEmpty {
                Text("No reports yet").foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(reports) { report in
                        if report.id != reports.first?.id { Divider() }
                        Button {
                            typing = false
                            note = ""
                            error = nil
                            selected = report
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 6) {
                                    metadata(report)
                                    if !isStudent { Text(names[report.studentID] ?? "Student").font(.headline) }
                                    Text(report.text).lineLimit(2)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 16).contentShape(Rectangle())
                        }.buttonStyle(.plain).multilineTextAlignment(.leading).disabled(loading || saving)
                    }
                }
                .padding(.horizontal, 16)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    private func metadata(_ report: ProjectBlocker, detail: Bool = false) -> some View {
        let open = report.status == .open
        let tint = open ? amber : green
        let date = DateFormatter()
        date.doesRelativeDateFormatting = true
        date.dateStyle = .medium
        date.timeStyle = .short
        return HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(open ? "Open" : "Resolved").bold().foregroundStyle(tint)
            Text("· \(detail ? "Reported " : "")\(date.string(from: report.createdAt))").foregroundStyle(.secondary)
        }.font(.footnote)
    }

    private func details(_ report: ProjectBlocker) -> some View {
        let supervisor = session.role == .supervisor
        let canResolve = supervisor && project?.status == .active && report.status == .open
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if supervisor {
                        Text(names[report.studentID] ?? "Student").font(.title2.bold())
                    }
                    if let project { Text(project.title).font(.subheadline).foregroundStyle(.secondary) }
                    VStack(alignment: .leading, spacing: 12) {
                        metadata(report, detail: true)
                        Text(report.text).font(.title3.weight(.medium)).textSelection(.enabled)
                            .padding(.leading, 14)
                            .overlay(alignment: .leading) { Rectangle().fill(UfuqTheme.action).frame(width: 3) }
                    }
                    if let date = report.resolvedAt {
                        Label("Resolved \(date.formatted())", systemImage: "checkmark.circle")
                            .font(.subheadline).foregroundStyle(green)
                        if let response = report.resolutionNote {
                            Text(supervisor ? "Note to student" : "Supervisor note").font(.headline)
                            Text(response).textSelection(.enabled)
                        }
                    } else if canResolve {
                        UfuqTextArea(label: "Note to student", prompt: "Add a note about how it was resolved",
                                     text: $note, focus: $editingNote, optional: true)
                            .disabled(saving)
                        if noteCount >= 1800 {
                            Text("\(noteCount.formatted()) / \(ProjectBlocker.limit.formatted())")
                                .font(.caption).foregroundStyle(noteCount > ProjectBlocker.limit ? UfuqTheme.destructive : amber)
                        }
                        if let error { Text(error).foregroundStyle(UfuqTheme.destructive) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(UfuqTheme.spacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if canResolve {
                    VStack(spacing: 6) {
                        Button(saving ? "Resolving…" : "Mark resolved") {
                            editingNote = false
                            confirmResolution = true
                        }
                        .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                        .disabled(saving || noteCount > ProjectBlocker.limit)
                        .confirmationDialog("Mark this blocker as resolved?", isPresented: $confirmResolution,
                                            titleVisibility: .visible) {
                            Button("Mark resolved") { Task { await save(resolving: report) } }
                            Button("Cancel", role: .cancel) {}
                        }
                        if let project, project.studentIDs.contains(report.studentID) {
                            let first = names[report.studentID]?.split(separator: " ").first.map(String.init)
                            let direct = project.studentIDs.count == 1 && project.supervisorIDs.count == 1
                            NavigationLink {
                                ProjectDiscussionView(projectID: projectID, studentID: report.studentID)
                            } label: {
                                Label(direct ? "Message \(first ?? "student")" : "Message team", systemImage: "bubble.left")
                                    .font(.subheadline.bold()).foregroundStyle(UfuqTheme.action)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.disabled(saving)
                        }
                    }.padding(.horizontal, UfuqTheme.spacing).padding(.top, 12)
                        .background(UfuqTheme.background).overlay(alignment: .top) { Divider() }
                }
            }
            .background { WorkspaceBackground() }
            .navigationTitle("Report details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { selected = nil }.disabled(saving)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
    }

    private var noteCount: Int {
        note.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
    }

    private func load() async {
        guard let uid = session.account?.id, session.role == .student || session.role == .supervisor else {
            loading = false
            error = "Project unavailable."
            return
        }
        let identity = key
        loading = true
        error = nil
        defer { if key == identity { loading = false } }
        do {
            let directory = FirebaseProjectMessagingService()
            let current = try await directory.project(id: projectID)
            let items = try await service.load(studentID: isStudent ? uid : studentID)
            var display: [String: String] = [:]
            if !isStudent {
                for id in Set(items.map(\.studentID)) where current.studentIDs.contains(id) {
                    display[id] = try? await directory.studentDisplayName(projectID: projectID, studentID: id)
                }
            }
            guard !Task.isCancelled, identity == key else { return }
            names = display
            project = current
            reports = items
        } catch {
            guard !Task.isCancelled, identity == key else { return }
            project = nil
            reports = []
            self.error = "Couldn’t load reports. Check your connection and project access."
        }
    }

    private func save(resolving report: ProjectBlocker? = nil) async {
        guard !saving, !loading, let uid = session.account?.id, project?.status == .active else { return }
        let identity = key
        saving = true
        typing = false
        confirmation = nil
        error = nil
        defer { saving = false }
        do {
            if let report {
                try await service.resolve(id: report.id, supervisorID: uid, note: note)
            } else {
                try await service.report(id: reportID, studentID: uid, text: draft)
            }
            guard identity == key else { return }
            selected = nil
            draft = ""
            reportID = UUID().uuidString
            await load()
            if identity == key { confirmation = report == nil ? "Blocker reported" : "Blocker resolved" }
        } catch {
            guard identity == key else { return }
            self.error = report == nil ? "Couldn’t send. Try again." : "Couldn’t resolve. Try again."
        }
    }
}
