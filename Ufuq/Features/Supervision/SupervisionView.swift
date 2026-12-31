//
//  SupervisionView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 05/12/2026.
//

import FirebaseFirestore
import SwiftUI
import UfuqModels

// A card can have two actions. Keep navigation on the list's parent so
// SwiftUI never treats the entire row as a link to both destinations.
enum SupervisorCardDestination: Hashable {
    case progress(AssignedStudentRecord)
    case submission(SupervisorMoodleItem)

    @MainActor @ViewBuilder func destination(isDemo: Bool) -> some View {
        switch self {
        case .progress(let student):
            SupervisorStudentProgressView(student: student, isDemo: isDemo)
        case .submission(let item):
            SupervisorMoodleSubmissionView(item: item, isDemo: isDemo)
        }
    }
}

struct SupervisionView: View {
    let isDemo: Bool
    @State private var selectedAction: SupervisorCardDestination?

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var requestID = UUID()
    @State private var snapshotKey: String?
    @State private var snapshot: SupervisionSnapshot?
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var studentNumbers: [String: String] = [:]
    @State private var selectedEntry: Entry?
    @State private var search = ""
    @State private var filter: StudentFilter = .all
    @State private var sort: StudentListSort = .actionPriority
    @State private var visibleCount = 10

    init(isDemo: Bool = false) {
        self.isDemo = isDemo
    }

    private enum StudentFilter: String, CaseIterable {
        case all = "All"
        case missed = "Missed"
        case review = "Review"
        case followUp = "Follow-up"
        case waiting = "Waiting"

        var symbol: String {
            switch self {
            case .all: "tray"
            case .missed: "exclamationmark.circle"
            case .review: "doc.text.magnifyingglass"
            case .followUp: "clock.arrow.circlepath"
            case .waiting: "hourglass"
            }
        }
    }

    private struct Entry: Identifiable, Hashable {
        let id: String
        let studentID: String
        let name: String
        let record: AssignedStudentRecord?

        var completion: Double {
            guard let record, record.applicableMilestonesCount > 0 else { return -1 }
            return Double(record.approvedMilestonesCount) / Double(record.applicableMilestonesCount)
        }

        func matches(_ filter: StudentFilter) -> Bool {
            switch filter {
            case .all: true
            case .missed: record?.hasMissedUpdate == true
            case .review: record?.actionKind == .moodle
            case .followUp: record?.statusTone == .revision || isOverdue
            case .waiting: record == nil
            }
        }

        var isOverdue: Bool {
            record?.hasMissedUpdate == true || (record?.statusTone == .attention && record?.currentDueAt != nil)
        }
    }

    private var entries: [Entry] {
        guard let snapshot else { return [] }
        let roster = snapshot.roster
        let projects = snapshot.assignedStudents.filter { roster == nil || roster?[$0.studentID] != nil }
        let placed = Set(projects.map(\.studentID))
        let waiting = (roster ?? [:]).compactMap { id, member in
            placed.contains(id) ? nil : Entry(id: "waiting-\(id)", studentID: id, name: member.name, record: nil)
        }
        return projects.map { student in
            Entry(id: student.id, studentID: student.studentID, name: roster?[student.studentID]?.name ?? student.studentLabel, record: student)
        } + waiting.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func filtered(_ entries: [Entry]) -> [Entry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = entries.filter { entry in
            entry.matches(filter) && (query.isEmpty || entry.name.localizedStandardContains(query)
                || entry.record?.projectTitle.localizedStandardContains(query) == true)
        }
        // The dashboard service already orders projects by action priority and due date.
        guard sort != .actionPriority else { return matches }
        return matches.sorted { lhs, rhs in
            switch sort {
            case .projectName:
                if (lhs.record == nil) != (rhs.record == nil) { return rhs.record == nil }
                let order = (lhs.record?.projectTitle ?? "").localizedStandardCompare(rhs.record?.projectTitle ?? "")
                if order != .orderedSame { return order == .orderedAscending }
            case .checkpointDueDate:
                let a = lhs.record?.currentDueAt ?? .distantFuture
                let b = rhs.record?.currentDueAt ?? .distantFuture
                if a != b { return a < b }
            case .milestoneCompletion:
                if lhs.completion != rhs.completion { return lhs.completion > rhs.completion }
            case .studentNameOrID, .actionPriority: break
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private var missedStudentsCount: Int {
        (snapshot?.assignedStudents ?? []).filter(\.hasMissedUpdate).count
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isDemo)-\(SupervisorRefreshCenter.shared.revision)"
    }

    // MARK: - Body

    var body: some View {
        WorkspaceList(title: "Students", presentation: .root) {
            if isDemo {
                Label("Preview data", systemImage: "eye").font(.caption).foregroundStyle(UfuqTheme.action)
            }
            let all = entries
            UfuqSearchFilters {
                StudentListSearchBar(search: $search, sort: $sort, includesStudentID: false) {
                    filter = .all
                }
                UfuqFilterBar(label: "Student status", selection: $filter, options: StudentFilter.allCases,
                              title: { option in
                    guard let snapshot, !snapshot.isLoadingDetails else { return option.rawValue }
                    return "\(option.rawValue) \(all.filter { $0.matches(option) }.count)"
                }, symbol: { $0.symbol })
            }
            if missedStudentsCount > 0 {
                Label(
                    missedStudentsCount == 1
                        ? "1 student has a missed progress update"
                        : "\(missedStudentsCount) students have missed progress updates",
                    systemImage: "exclamationmark.circle.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
            }
            if let snapshot { SupervisionLoadNotice(snapshot: snapshot) }
            studentsContentSection(filtered(all), hasEntries: !all.isEmpty)
        }
        .navigationDestination(item: $selectedAction) { action in
            action.destination(isDemo: isDemo)
        }
        .navigationDestination(item: $selectedEntry) { entry in
            SupervisorContactView(studentID: entry.studentID, name: entry.name,
                                  cohortIDs: snapshot?.roster?[entry.studentID]?.cohortIDs.sorted() ?? [],
                                  student: entry.record, isDemo: isDemo)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: search) { visibleCount = 10 }
        .onChange(of: filter) { visibleCount = 10 }
        .onChange(of: sort) { visibleCount = 10 }
        .modifier(SupervisorNameUpdates(snapshot: $snapshot, enabled: !isDemo && !isLoading))
        .task(id: sessionTaskKey) {
            await load()
        }
        .refreshable {
            // The scroll view can cancel its gesture task when rows change.
            await Task { @MainActor in
                await load()
            }.value
        }
    }

    @ViewBuilder
    private func studentsContentSection(_ students: [Entry], hasEntries: Bool) -> some View {
        if isLoading && snapshot == nil {
            UfuqPageLoadingView("Loading assigned students…")
        } else if let errorMessage, snapshot == nil {
            UfuqCard {
                Label("Unable to Load Assigned Students", systemImage: "exclamationmark.triangle")
                    .font(.headline)

                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)

                Button("Try again") {
                    Task { await load() }
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
            }
        } else if students.isEmpty {
            if hasEntries {
                ContentUnavailableView {
                    Label("No matching students", systemImage: "magnifyingglass")
                } actions: {
                    Button("Clear filters") {
                        search = ""
                        filter = .all
                        sort = .actionPriority
                    }
                }
            } else {
                ContentUnavailableView("No assigned students", systemImage: "person.2",
                                       description: Text("Students assigned to you will appear here."))
            }
        } else {
            Section {
                ForEach(students.prefix(visibleCount)) { entry in
                    Group {
                        if let student = entry.record {
                            StudentProgressCard(
                                userID: entry.studentID, name: entry.name, identifier: studentNumbers[entry.studentID], onViewStudent: { selectedEntry = entry },
                                status: student.statusLabel,
                                statusColor: SupervisionToneStyle.color(for: student.statusTone, colorScheme: colorScheme),
                                project: student.projectTitle,
                                milestone: student.isPlacementComplete
                                    ? "Placement complete"
                                    : (student.applicableMilestonesCount == 0
                                        ? student.supportingText : student.currentMilestoneTitle),
                                approved: student.approvedMilestonesCount,
                                total: student.applicableMilestonesCount,
                                dueAt: student.isPlacementComplete || student.approvedMilestonesCount >= student.applicableMilestonesCount
                                    ? nil : student.currentDueAt,
                                compact: true, overdue: entry.isOverdue
                            ) {
                                VStack(alignment: .leading, spacing: 8) {
                                    if student.hasMissedUpdate && student.statusLabel != "Missed update" {
                                        Label(
                                            student.missedMilestonesCount == 1
                                                ? "1 missed progress update"
                                                : "\(student.missedMilestonesCount) missed progress updates",
                                            systemImage: "exclamationmark.circle.fill"
                                        )
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(SupervisionToneStyle.color(for: .attention, colorScheme: colorScheme))
                                    }
                                    let layout = dynamicTypeSize.isAccessibilitySize
                                        ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
                                        : AnyLayout(HStackLayout(spacing: 10))
                                    layout { studentActionLink(student) }
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            StudentProgressCard(userID: entry.studentID, name: entry.name, identifier: studentNumbers[entry.studentID], onViewStudent: { selectedEntry = entry }, status: "Waiting", statusColor: UfuqTheme.gold,
                                                project: "Awaiting placement or project access", milestone: "",
                                                approved: 0, total: 0, dueAt: nil, compact: true) {
                                EmptyView()
                            }
                        }
                    }
                    .task(id: snapshot?.roster?[entry.studentID]?.cohortIDs) {
                        guard !isDemo, let cohorts = snapshot?.roster?[entry.studentID]?.cohortIDs else { return }
                        let contact = await SupervisorContactView.lookup(entry.studentID, in: cohorts.sorted())
                        guard !Task.isCancelled else { return }
                        studentNumbers[entry.studentID] = contact?.universityStudentNumber
                    }
                }
                UfuqPaginationControl(visibleCount: $visibleCount, total: students.count, pageSize: 10)
            }
        }
    }

    @ViewBuilder private func studentActionLink(_ student: AssignedStudentRecord) -> some View {
        Button { selectedAction = .progress(student) } label: {
            Text("Progress")
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("View progress for \(student.studentLabel)")
        if student.actionKind == .moodle {
            Button { selectedAction = .submission(SupervisorMoodleItem(student: student)) } label: {
                Text("Review")
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(UfuqTheme.onAction)
            .accessibilityLabel("Review submission for \(student.studentLabel)")
        }
    }

    // MARK: - Data Loading

    @MainActor
    private func load() async {
        if isDemo {
            #if DEBUG
            snapshot = .previewSample
            #else
            snapshot = nil
            #endif
            errorMessage = nil
            isLoading = false
            return
        }

        let request = UUID()
        requestID = request
        let key = sessionTaskKey
        if snapshotKey != key { snapshot = nil }
        errorMessage = nil
        isLoading = true
        defer { if requestID == request { isLoading = false } }

        guard let account = authentication.account,
              authentication.role == .supervisor else {
            snapshot = nil
            errorMessage = "Sign in with an authorized academic supervisor account to load assigned students."
            return
        }

        do {
            let loaded = try await SupervisorDashboardService().fetchSnapshot(uid: account.id)
            guard !Task.isCancelled, requestID == request, authentication.account?.id == account.id,
                  authentication.role == .supervisor else { return }
            guard sessionTaskKey == key else { return }
            snapshotKey = key
            snapshot = loaded
        } catch {
            guard !Task.isCancelled, requestID == request,
                  authentication.account?.id == account.id, authentication.role == .supervisor else { return }
            snapshot = nil
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Previews

#Preview("Light Mode") {
    NavigationStack {
        SupervisionView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Dark Mode") {
    NavigationStack {
        SupervisionView(isDemo: true)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

private struct SupervisorContactView: View {
    let studentID: String
    let name: String
    let cohortIDs: [String]
    let student: AssignedStudentRecord?
    let isDemo: Bool

    @Environment(AuthenticatedSession.self) private var session
    @Environment(ChatInboxStore.self) private var inbox: ChatInboxStore?
    @State private var contact: AcademicDirectoryEntry?
    @State private var loading = true
    @State private var opening = false
    @State private var chatFailed = false
    @State private var room: ProjectRoom?

    var body: some View {
        WorkspacePage(title: "Student Details") {
            if let contact {
                DirectoryAccountSummary(userID: contact.id, name: contact.displayName, status: contact.accountStatus) {
                    DirectoryDetailRow("Student ID", contact.universityStudentNumber ?? "Not recorded",
                                       symbol: "person.text.rectangle")
                    Divider()
                    DirectoryDetailRow("University email", contact.email, symbol: "envelope")
                    Divider()
                    placement
                }
                DirectoryEmailButton(entry: contact)
            } else if loading {
                UfuqPageLoadingView("Loading student details…")
            } else {
                Text(name).font(.title2.bold())
                UfuqGlassCard { placement }
                Text("Contact details unavailable. Check your connection and assignment.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                if !cohortIDs.isEmpty {
                    Button("Try again") { Task { await load() } }
                }
            }
            if student == nil, !isDemo, let supervisorID = session.account?.id,
               let cohort = contact?.cohortID ?? cohortIDs.first {
                NavigationLink {
                    AcademicConversationView(chat: AcademicChat(studentID: studentID, supervisorID: supervisorID, cohort: cohort))
                } label: {
                    Label("Message student", systemImage: "message")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                        .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.12), interactive: true)
                }
                .buttonStyle(.plain)
            } else if let student, !isDemo {
                Button {
                    Task { await message(student) }
                } label: {
                    Label(opening ? "Opening chat…" : "Message student", systemImage: "message")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                        .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.12), interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(opening)
            }
        }
        .task(id: session.account?.id) { await load() }
        .navigationDestination(item: $room) { room in
            if let student { ProjectDiscussionView(projectID: student.projectID, room: room) }
        }
        .alert("Couldn’t open chat", isPresented: $chatFailed) {
            Button("OK") {}
        } message: {
            Text("Check your connection and project access, then try again.")
        }
    }

    private var placement: some View {
        DirectoryDetailRow("Project", student?.projectTitle ?? "Awaiting placement or project access", symbol: "folder")
    }

    private func load() async {
        contact = nil
        loading = true
        defer { loading = false }
        guard !isDemo, session.role == .supervisor, let uid = session.account?.id else { return }
        let result = await Self.lookup(studentID, in: cohortIDs)
        guard !Task.isCancelled, session.account?.id == uid else { return }
        contact = result
    }

    static func lookup(_ studentID: String, in cohortIDs: [String]) async -> AcademicDirectoryEntry? {
        for cohort in cohortIDs {
            let ref = Firestore.firestore().collection("academicDirectory").document(cohort)
                .collection("accounts").document(studentID)
            guard let doc = try? await ref.getDocument(source: .server),
                  let entry = try? doc.data(as: AcademicDirectoryEntry.self),
                  entry.id == studentID, entry.cohortID == cohort, entry.role == .student,
                  entry.accountStatus == .active else { continue }
            return entry
        }
        return nil
    }

    private func message(_ student: AssignedStudentRecord) async {
        guard !opening, session.role == .supervisor, let uid = session.account?.id else { return }
        opening = true
        defer { opening = false }
        do {
            let chat = try await ProjectRoom.open(project: student.projectID, members: [uid, studentID], title: "")
            guard session.account?.id == uid else { return }
            room = chat
            await inbox?.refresh()
        } catch { chatFailed = true }
    }
}
