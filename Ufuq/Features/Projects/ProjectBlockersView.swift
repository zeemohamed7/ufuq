import SwiftUI
import UfuqModels

struct ProjectBlockersView: View {
    let projectID: String
    var studentID: String?
    var initialReportID: String?
    @Environment(AuthenticatedSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var project: Project?
    @State private var reports: [ProjectBlocker] = []
    @State private var names: [String: String] = [:]
    @State private var draft = ""
    @State private var category: ProjectBlocker.Category?
    @State private var urgency: ProjectBlocker.Urgency?
    @State private var reportID = UUID().uuidString
    @State private var selected: ProjectBlocker?
    @State private var confirmResolution = false
    @State private var confirmEscalation = false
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
    private var isCoordinator: Bool { session.role == .coordinator }
    private var key: String {
        "\(projectID)/\(studentID ?? "")/\(session.account?.id ?? "")/\(session.role?.rawValue ?? "")"
    }

    private var canReport: Bool { isStudent && project?.status == .active }
    private var amber: Color { scheme == .dark ? UfuqTheme.gold : Color(red: 0.57, green: 0.33, blue: 0) }
    private var green: Color { scheme == .dark ? UfuqTheme.success : Color(red: 0.03, green: 0.42, blue: 0.23) }
    private var resolvedColor: Color { SupervisionToneStyle.color(for: .approved, colorScheme: scheme) }

    var body: some View {
        Group {
            if initialReportID != nil {
                if let selected {
                    details(selected)
                } else if loading {
                    UfuqLoadingView("Loading report…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack {
                        ContentUnavailableView("Couldn’t load report", systemImage: "exclamationmark.triangle",
                                               description: Text(error ?? "This report is no longer available."))
                        Button("Try again") { Task { await loadInitialReport() } }
                            .buttonStyle(UfuqPrimaryButtonStyle())
                        Button("Done") { dismiss() }.frame(minHeight: 44)
                    }.padding(UfuqTheme.spacing)
                }
            } else {
                overview
            }
        }
        .task(id: key) {
            project = nil
            reports = []
            names = [:]
            draft = ""
            category = nil
            urgency = nil
            selected = nil
            confirmation = nil
            reportID = UUID().uuidString
            await loadInitialReport()
        }
        .sheet(item: Binding(get: { initialReportID == nil ? selected : nil },
                             set: { if initialReportID == nil { selected = $0 } })) { report in
            details(report)
        }
    }

    private func loadInitialReport() async {
        await load()
        if let initialReportID {
            selected = reports.first { $0.id == initialReportID }
        }
    }

    private var overview: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    VStack(alignment: .leading, spacing: 4) {
                        if isStudent {
                            Text(project == nil || canReport ? "Report a blocker" : "Project blockers")
                                .font(.title.bold()).accessibilityAddTraits(.isHeader)
                        }
                        if let project, isStudent || reports.isEmpty {
                            Text(project.title).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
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
                        UfuqLoadingView("Loading reports…").frame(maxWidth: .infinity)
                    } else if let project {
                        if isStudent {
                            history
                        } else if reports.isEmpty {
                            ContentUnavailableView(isCoordinator ? "No escalated blockers" : "No reported blockers",
                                                   systemImage: "checkmark.circle")
                        } else {
                            let items = reports.map { report in
                                BlockerQueueItem(project: project, report: report, studentName: studentName(report),
                                                 escalatorName: report.escalatedBy.flatMap { project.supervisorDisplayName(for: $0) })
                            }
                            BlockerQueueList(kind: isCoordinator ? .escalated : .reported, items: items) { item in
                                note = ""
                                error = nil
                                selected = item.report
                            }
                            .disabled(loading || saving)
                        }
                    }
                }
                .padding(.horizontal, UfuqTheme.spacing).padding(.vertical, isStudent ? 12 : UfuqTheme.spacing)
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
                    .disabled(loading || saving || category == nil || urgency == nil ||
                              ProjectBlocker.validatedText(draft) == nil)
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
        .workspaceScreenTitle(isStudent ? "" : isCoordinator ? "Escalated blockers" : "Project blockers",
                              presentation: .pushed)
        .toolbar(isStudent ? .hidden : .visible, for: .tabBar)
        .task(id: confirmation) {
            guard confirmation != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { confirmation = nil }
        }
        .refreshable { if !saving && !loading { await load() } }
    }

    private func form(_ project: Project) -> some View {
        let count = draft.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        let privacy = switch project.supervisorIDs.count {
        case 0: "Your supervisor can see this once assigned. Escalated reports are visible to your cohort coordinator."
        case 1: "Only you and your supervisor can see this. Escalated reports are also visible to your cohort coordinator."
        default: "Only you and your supervisors can see this. Escalated reports are also visible to your cohort coordinator."
        }
        return VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                categoryField
                urgencyField
            }
            .disabled(saving)
            .padding(.bottom, 11)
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

    private var categoryField: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Category").font(.subheadline.bold())
            Menu {
                Picker("Category", selection: $category) {
                    Text("Select a category").tag(Optional<ProjectBlocker.Category>.none)
                    ForEach(ProjectBlocker.Category.allCases, id: \.self) { value in
                        Label(value.title, systemImage: value.symbol).tag(Optional(value))
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: category?.symbol ?? "tag")
                        .foregroundStyle(UfuqTheme.action)
                    Text(category?.title ?? "Select a category")
                        .foregroundStyle(UfuqTheme.ink.opacity(category == nil ? 0.7 : 1))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.footnote.bold())
                        .foregroundStyle(UfuqTheme.action)
                }
                .padding(14)
                .glassControl(selected: category != nil)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Category")
            .accessibilityValue(category?.title ?? "Select a category")
        }
    }

    private var urgencyField: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Urgency").font(.subheadline.bold())
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { urgencyOptions }
                VStack(spacing: 8) { urgencyOptions }
            }
            if let urgency {
                Text(urgency.description).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }

    private var urgencyOptions: some View {
        ForEach(ProjectBlocker.Urgency.allCases, id: \.self) { level in
            let active = urgency == level
            let tint = urgencyColor(level)
            let shape = RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            Button {
                typing = false
                urgency = level
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: active ? "checkmark.circle.fill" : level.symbol)
                    Text(level.title)
                }
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(tint)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 46)
                .ufuqGlass(radius: UfuqTheme.controlRadius, tint: tint.opacity(active ? 0.18 : 0.04),
                           interactive: true)
                .overlay { shape.strokeBorder(tint.opacity(active ? 1 : 0.25), lineWidth: active ? 2 : 1) }
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(level.title) urgency")
            .accessibilityHint(level.description)
            .accessibilityAddTraits(active ? .isSelected : [])
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("My reports")
                .textCase(.uppercase).font(.footnote.bold()).foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityAddTraits(.isHeader)
            if reports.isEmpty {
                Text("No reports yet").foregroundStyle(UfuqTheme.secondaryText).padding(.vertical, 8)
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
                                    classification(report)
                                    if report.isEscalated {
                                        Label("Escalated to coordinator", systemImage: "arrow.up.circle")
                                            .font(.footnote.weight(.medium)).foregroundStyle(UfuqTheme.destructive)
                                    }
                                    Text(report.text).lineLimit(2)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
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

    private func urgencyColor(_ urgency: ProjectBlocker.Urgency) -> Color {
        switch urgency {
        case .low: green
        case .medium: amber
        case .high: UfuqTheme.destructive
        }
    }

    @ViewBuilder
    private func classification(_ report: ProjectBlocker) -> some View {
        if report.category != nil || report.urgency != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { classificationLabels(report) }.fixedSize()
                VStack(alignment: .leading, spacing: 4) { classificationLabels(report) }
            }
            .font(.footnote.weight(.medium))
        }
    }

    @ViewBuilder
    private func classificationLabels(_ report: ProjectBlocker) -> some View {
        if let category = report.category {
            Label(category.title, systemImage: category.symbol).foregroundStyle(UfuqTheme.action)
        }
        if let urgency = report.urgency {
            Label("\(urgency.title) urgency", systemImage: urgency.symbol)
                .foregroundStyle(urgencyColor(urgency))
        }
    }

    private func metadata(_ report: ProjectBlocker) -> some View {
        let open = report.status == .open
        let tint = open ? amber : resolvedColor
        let date = DateFormatter()
        date.doesRelativeDateFormatting = true
        date.dateStyle = .medium
        date.timeStyle = .short
        return HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(open ? "Open" : "Resolved").bold().foregroundStyle(tint)
            Text("· \(date.string(from: report.createdAt))").foregroundStyle(UfuqTheme.secondaryText)
            if report.isEscalated {
                Text("· Escalated").foregroundStyle(UfuqTheme.destructive).bold()
            }
        }.font(.footnote)
    }

    private func details(_ report: ProjectBlocker) -> some View {
        let supervisor = session.role == .supervisor
        let canResolve = project?.status == .active && report.status == .open &&
            (supervisor || (isCoordinator && report.isEscalated))
        let canEscalate = project?.status == .active && report.status == .open && !report.isEscalated &&
            (supervisor || (isStudent && report.studentID == session.account?.id))
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    reportIdentity(report)
                    reportCard(report)
                    if let error, canEscalate && !canResolve {
                        Text(error).foregroundStyle(UfuqTheme.destructive)
                    }
                    if canResolve && report.status == .open {
                        UfuqTextArea(label: "Resolution note", prompt: "How was this resolved?",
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
                if canResolve || (report.isEscalated && (isCoordinator || isStudent)) {
                    VStack(spacing: 6) {
                        if canResolve {
                            Button(saving ? "Resolving…" : "Mark resolved") {
                                editingNote = false
                                confirmResolution = true
                            }
                            .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                            .disabled(saving || noteCount > ProjectBlocker.limit)
                        }
                        if canResolve && canEscalate {
                            Button("Escalate to coordinator", systemImage: "arrow.up.circle") {
                                editingNote = false
                                confirmEscalation = true
                            }
                            .font(.subheadline.bold()).foregroundStyle(UfuqTheme.action)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .disabled(saving)
                        }
                        if supervisor && canResolve, let project, project.studentIDs.contains(report.studentID) {
                            let first = studentFirstName(report)
                            let direct = project.studentIDs.count == 1 && project.supervisorIDs.count == 1
                            NavigationLink {
                                ProjectDiscussionView(projectID: projectID, studentID: report.studentID)
                            } label: {
                                Label(direct ? "Message \(first ?? "student")" : "Message team", systemImage: "bubble.left")
                                    .font(.subheadline.bold()).foregroundStyle(UfuqTheme.action)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.disabled(saving)
                        }
                        if report.isEscalated && (isCoordinator || (isStudent && report.studentID == session.account?.id)) {
                            NavigationLink {
                                if isCoordinator, let uid = session.account?.id {
                                    PrivateBlockerConversationView(projectID: projectID, blockerID: report.id, coordinatorID: uid)
                                } else {
                                    PrivateBlockerConversationsView(projectID: projectID, blockerID: report.id)
                                }
                            } label: {
                                Label(isCoordinator ? "Message \(studentFirstName(report) ?? "student")" : "Messages with coordinators",
                                      systemImage: "bubble.left")
                                    .font(.subheadline.bold()).foregroundStyle(UfuqTheme.action)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.disabled(saving)
                        }
                    }.padding(.horizontal, UfuqTheme.spacing).padding(.top, 12)
                        .background(UfuqTheme.background).overlay(alignment: .top) { Divider() }
                } else if canEscalate {
                    Button("Escalate to coordinator", systemImage: "arrow.up.circle") {
                        confirmEscalation = true
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle()).clipShape(Capsule())
                    .disabled(saving)
                    .padding(.horizontal, UfuqTheme.spacing).padding(.vertical, 12)
                    .background(UfuqTheme.background).overlay(alignment: .top) { Divider() }
                }
            }
            .alert(confirmEscalation ? "Escalate this blocker?" : "Mark this blocker as resolved?",
                   isPresented: Binding(
                    get: { confirmEscalation || confirmResolution },
                    set: { if !$0 { confirmEscalation = false; confirmResolution = false } }
                   )) {
                Button("Cancel", role: .cancel) {}
                Button(confirmEscalation ? "Escalate" : "Mark resolved",
                       role: confirmEscalation ? .destructive : nil) {
                    if confirmEscalation {
                        confirmEscalation = false
                        Task { await escalate(report) }
                    } else {
                        confirmResolution = false
                        Task { await save(resolving: report) }
                    }
                }
            } message: {
                Text(confirmEscalation
                     ? "The authorised coordinator for this cohort will be able to review and resolve it."
                     : "The student will see that this report has been resolved.")
            }
            .background { WorkspaceBackground() }
            .navigationTitle("Report details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if initialReportID != nil { dismiss() } else { selected = nil }
                    }.disabled(saving)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
    }

    private func studentName(_ report: ProjectBlocker) -> String {
        let ownName = isStudent && report.studentID == session.account?.id ? session.account?.displayName : nil
        let name = (names[report.studentID] ?? ownName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name.contains("@") ? "Student" : name
    }

    private func studentFirstName(_ report: ProjectBlocker) -> String? {
        let name = studentName(report)
        return name == "Student" ? nil : name.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    private func reportIdentity(_ report: ProjectBlocker) -> some View {
        let name = studentName(report)
        let initials = name.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
        return HStack(spacing: UfuqTheme.contentSpacing) {
            Text(initials)
                .font(.caption.bold())
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 44, height: 44)
                .background(UfuqTheme.action.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline.bold())
                if let project {
                    Text(project.title).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
    }

    private func reportCard(_ report: ProjectBlocker) -> some View {
        let status = report.status == .resolved ? "Resolved" : report.isEscalated ? "Escalated" : "Open"
        let color = report.status == .resolved ? resolvedColor : report.isEscalated ? UfuqTheme.destructive : amber
        return UfuqGlassCard {
            ViewThatFits(in: .horizontal) {
                HStack {
                    reportStatus(status, color: color).fixedSize()
                    Spacer(minLength: 12)
                    reportTimestamp(report).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    reportStatus(status, color: color)
                    reportTimestamp(report)
                }
            }
            Text(report.text).font(.title3.weight(.medium)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { reportClassification(report) }.fixedSize()
                VStack(alignment: .leading, spacing: 6) { reportClassification(report) }
            }
            .font(.footnote.weight(.medium))
            if let date = report.resolvedAt {
                Divider()
                Text("Resolution date · \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                if let response = report.resolutionNote {
                    Text("Resolution note").font(.subheadline.bold())
                    Text(response).textSelection(.enabled)
                }
            }
        }
    }

    private func reportStatus(_ status: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(status).font(.footnote.bold()).foregroundStyle(color)
        }
    }

    private func reportTimestamp(_ report: ProjectBlocker) -> some View {
        Text(report.createdAt, format: .dateTime.day().month(.abbreviated).year().hour().minute())
            .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            .accessibilityLabel("Reported \(report.createdAt.formatted(date: .abbreviated, time: .shortened))")
    }

    @ViewBuilder
    private func reportClassification(_ report: ProjectBlocker) -> some View {
        if let category = report.category {
            Label(category.title, systemImage: category.symbol).foregroundStyle(UfuqTheme.action)
        } else {
            Label("Category not specified", systemImage: "tag").foregroundStyle(UfuqTheme.secondaryText)
        }
        if let urgency = report.urgency {
            Label("\(urgency.title) urgency", systemImage: urgency.symbol).foregroundStyle(urgencyColor(urgency))
        } else {
            Label("Urgency not specified", systemImage: "exclamationmark.circle").foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private var noteCount: Int {
        note.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
    }

    private func load() async {
        guard let uid = session.account?.id,
              session.role == .student || session.role == .supervisor || session.role == .coordinator else {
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
            let items = try await service.load(studentID: isStudent ? uid : studentID,
                                               escalatedOnly: isCoordinator)
            var display: [String: String] = [:]
            if session.role == .supervisor {
                for id in Set(items.map(\.studentID)) where current.studentIDs.contains(id) {
                    display[id] = try? await directory.studentDisplayName(projectID: projectID, studentID: id)
                }
            } else if isCoordinator {
                let entries = try await FirebaseAcademicAccessService()
                    .academicDirectory(cohortID: current.cohortID, role: .student)
                display = try await service.coordinatorNames(project: current, reports: items,
                    directoryNames: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.displayName) }))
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
                try await service.resolve(id: report.id, resolverID: uid, note: note)
            } else {
                guard let category, let urgency else {
                    error = "Choose a category and urgency."
                    return
                }
                try await service.report(id: reportID, studentID: uid, text: draft,
                                         category: category, urgency: urgency)
            }
            guard identity == key else { return }
            if report != nil && initialReportID != nil {
                dismiss()
                return
            }
            selected = nil
            draft = ""
            category = nil
            urgency = nil
            reportID = UUID().uuidString
            await load()
            if identity == key { confirmation = report == nil ? "Blocker reported" : "Blocker resolved" }
        } catch {
            guard identity == key else { return }
            self.error = report == nil ? "Couldn’t send. Try again." : "Couldn’t resolve. Try again."
        }
    }

    private func escalate(_ report: ProjectBlocker) async {
        guard !saving, let uid = session.account?.id else { return }
        let identity = key
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await service.escalate(id: report.id, actorID: uid)
            guard identity == key else { return }
            if initialReportID != nil {
                dismiss()
                return
            }
            selected = nil
            await load()
            if identity == key { confirmation = "Blocker escalated to coordinator" }
        } catch {
            guard identity == key else { return }
            self.error = "Couldn’t escalate. Refresh and try again."
        }
    }
}

private extension ProjectBlocker.Category {
    var symbol: String {
        switch self {
        case .technicalIssue: "wrench.and.screwdriver"
        case .supervisorRelatedIssue: "person.badge.shield.checkmark"
        case .workplaceIssue: "building.2"
        case .teamConflict: "person.2"
        case .timeManagement: "clock"
        case .other: "ellipsis.circle"
        }
    }
}

private extension ProjectBlocker.Urgency {
    var symbol: String {
        switch self {
        case .low: "arrow.down"
        case .medium: "equal"
        case .high: "arrow.up"
        }
    }
}
