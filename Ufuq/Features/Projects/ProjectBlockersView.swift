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
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @State private var confirmation: String?
    @FocusState private var typing: Bool

    private var service: FirebaseProjectBlockerService { .init(projectID: projectID) }
    private var isStudent: Bool { session.role == .student }
    private var key: String {
        "\(projectID)/\(studentID ?? "")/\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let project {
                    Text(project.title).font(.headline)
                    if project.status != .active {
                        Label("Project closed · Read only", systemImage: "lock")
                    } else if isStudent {
                        form(project)
                    }
                }
                if let confirmation {
                    Label(confirmation, systemImage: "checkmark.circle").foregroundStyle(.green)
                }
                if let error {
                    Text(error).foregroundStyle(UfuqTheme.destructive)
                    if project == nil {
                        Button("Try again") { Task { await load() } }.frame(minHeight: 44)
                    }
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let project {
                    Text(isStudent ? "My reports" : "Reported blockers").font(.title3.bold())
                    if reports.isEmpty {
                        Text("No blockers reported").foregroundStyle(.secondary)
                    }
                    ForEach(reports) { report in
                        UfuqCard {
                            HStack {
                                let open = report.status == .open
                                Label(open ? "Open" : "Resolved", systemImage: open ? "flag.fill" : "checkmark.circle")
                                    .foregroundStyle(open ? UfuqTheme.gold : Color.green)
                                Spacer()
                                Text(report.createdAt, format: .dateTime.day().month().year().hour().minute())
                                    .foregroundStyle(.secondary)
                            }.font(.caption.bold())
                            if !isStudent { Text(names[report.studentID] ?? "Student").font(.headline) }
                            Text(report.text).textSelection(.enabled)
                            if let date = report.resolvedAt {
                                Text("Resolved \(date.formatted())").font(.caption).foregroundStyle(.secondary)
                            } else if session.role == .supervisor && project.status == .active && report.status == .open {
                                Button("Mark resolved") { selected = report }
                                    .frame(minHeight: 44).disabled(saving)
                            }
                        }
                    }
                }
            }.padding(UfuqTheme.spacing).frame(maxWidth: 650, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(UfuqTheme.background)
        .foregroundStyle(UfuqTheme.ink)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(isStudent && project?.status == .active ? "Report blocker" : "Project blockers")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: key) {
            project = nil
            reports = []
            names = [:]
            draft = ""
            confirmation = nil
            reportID = UUID().uuidString
            await load()
        }
        .refreshable { if !saving { await load() } }
        .confirmationDialog("Mark this blocker as resolved?", isPresented: Binding(
            get: { selected != nil }, set: { if !$0 { selected = nil } }
        ), titleVisibility: .visible, presenting: selected) { report in
            Button("Mark resolved") { Task { await save(resolving: report) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.text) }
    }

    private func form(_ project: Project) -> some View {
        UfuqCard {
            Label("What’s blocking you?", systemImage: "flag").font(.headline)
            TextField("Describe the issue and the help you need", text: $draft, axis: .vertical)
                .lineLimit(4...10).focused($typing).disabled(saving)
                .padding(12).background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: draft) { confirmation = nil }
            Text("\(draft.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count) / \(ProjectBlocker.limit)")
                .font(.caption).frame(maxWidth: .infinity, alignment: .trailing)
            Text(project.supervisorIDs.isEmpty
                 ? "Your report will be available when a supervisor is assigned."
                 : "Only you and your assigned supervisors can see this report.")
                .font(.footnote).foregroundStyle(.secondary)
            Button(saving ? "Reporting…" : "Report blocker") { Task { await save() } }
                .buttonStyle(UfuqPrimaryButtonStyle())
                .disabled(loading || saving || ProjectBlocker.validatedText(draft) == nil)
        }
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
                try await service.resolve(id: report.id, supervisorID: uid)
            } else {
                try await service.report(id: reportID, studentID: uid, text: draft)
            }
            guard identity == key else { return }
            draft = ""
            reportID = UUID().uuidString
            await load()
            if identity == key { confirmation = report == nil ? "Blocker reported" : "Blocker resolved" }
        } catch {
            guard identity == key else { return }
            self.error = "Couldn’t save. Refresh to check project access and try again."
        }
    }
}
