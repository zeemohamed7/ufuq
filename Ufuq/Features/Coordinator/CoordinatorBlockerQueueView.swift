import Observation
import SwiftUI
import UfuqModels

struct CoordinatorBlockerItem: Identifiable {
    let project: Project
    let report: ProjectBlocker
    let studentName: String
    let escalatorName: String?
    var id: String { "\(project.id)/\(report.id)" }
}

@MainActor
@Observable
final class CoordinatorBlockerStore {
    private(set) var items: [CoordinatorBlockerItem] = []
    private(set) var loading = false
    private(set) var failed = false
    private(set) var hasLoaded = false
    private(set) var namesUnavailable = false
    private var requestID = UUID()

    var openItems: [CoordinatorBlockerItem] {
        items.filter { $0.report.status == .open }
    }

    func clear() {
        requestID = UUID()
        items = []
        loading = false
        failed = false
        hasLoaded = false
        namesUnavailable = false
    }

    func load(uid: String) async {
        let request = UUID()
        requestID = request
        items = []
        loading = true
        failed = false
        hasLoaded = false
        namesUnavailable = false
        defer { if requestID == request { loading = false } }
        do {
            let projects = try await FirebaseProjectService().projects(uid: uid, role: .coordinator)
            var namesByCohort: [String: [String: String]] = [:]
            var supervisorsByCohort: [String: [String: String]] = [:]
            var result: [CoordinatorBlockerItem] = []
            var seenProjects = Set<String>()
            var missingNames = false
            for project in projects where seenProjects.insert(project.id).inserted {
                try Task.checkCancellation()
                let reports = try await FirebaseProjectBlockerService(projectID: project.id)
                    .load(studentID: nil, escalatedOnly: true)
                guard !reports.isEmpty else { continue }
                if namesByCohort[project.cohortID] == nil {
                    do {
                        let entries = try await FirebaseAcademicAccessService()
                            .academicDirectory(cohortID: project.cohortID, role: .student)
                        namesByCohort[project.cohortID] = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.displayName) })
                    } catch {
                        try Task.checkCancellation()
                        namesByCohort[project.cohortID] = [:]
                        missingNames = true
                    }
                }
                let directoryNames = namesByCohort[project.cohortID] ?? [:]
                var names = directoryNames.filter {
                    !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.contains("@")
                }
                do {
                    names = try await FirebaseProjectBlockerService(projectID: project.id)
                        .coordinatorNames(project: project, reports: reports, directoryNames: directoryNames)
                } catch {
                    try Task.checkCancellation()
                    missingNames = true
                }
                if reports.contains(where: { $0.escalatedBy != nil && $0.escalatedBy != $0.studentID }),
                   supervisorsByCohort[project.cohortID] == nil {
                    do {
                        let entries = try await FirebaseAcademicAccessService()
                            .academicDirectory(cohortID: project.cohortID, role: .supervisor)
                        supervisorsByCohort[project.cohortID] = Dictionary(
                            uniqueKeysWithValues: entries.filter {
                                !$0.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                !$0.displayName.contains("@")
                            }.map { ($0.id, $0.displayName) }
                        )
                    } catch {
                        try Task.checkCancellation()
                        supervisorsByCohort[project.cohortID] = [:]
                        missingNames = true
                    }
                }
                for report in reports {
                    if names[report.studentID] == nil { missingNames = true }
                    let escalator = report.escalatedBy.flatMap { id in
                        id == report.studentID ? names[id] : supervisorsByCohort[project.cohortID]?[id]
                    }
                    if report.escalatedBy != nil && escalator == nil { missingNames = true }
                    result.append(.init(project: project, report: report,
                                        studentName: names[report.studentID] ?? "Student name unavailable",
                                        escalatorName: escalator))
                }
            }
            guard !Task.isCancelled, requestID == request else { return }
            items = result.sorted {
                if ProjectBlocker.prioritizes($0.report, over: $1.report) { return true }
                if ProjectBlocker.prioritizes($1.report, over: $0.report) { return false }
                return $0.project.id < $1.project.id
            }
            namesUnavailable = missingNames
            hasLoaded = true
        } catch {
            guard !Task.isCancelled, requestID == request else { return }
            failed = true
        }
    }
}

struct CoordinatorBlockerActionRow: View {
    let item: CoordinatorBlockerItem
    var showsDetails = false
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var resolved: Bool { item.report.status != .open }
    private var tint: Color {
        resolved ? SupervisionToneStyle.color(for: .approved, colorScheme: scheme) : UfuqTheme.destructive
    }
    private var metadata: String {
        [item.report.urgency.map { "\($0.title) urgency" }, item.report.category?.title]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            Image(systemName: resolved ? "checkmark.circle" : "flag")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text(resolved ? "Resolved" : showsDetails ? "Open" : "Escalated blocker")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                Text(item.project.title).font(.headline)
                Text(item.studentName)
                    .font(.subheadline).foregroundStyle(.secondary)
                if item.report.escalatedBy != item.report.studentID {
                    Text("Escalated by \(item.escalatorName ?? "name unavailable")")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Text((item.report.escalatedAt ?? item.report.createdAt).formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                if showsDetails {
                    if !metadata.isEmpty {
                        Text(metadata).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Text(item.report.text).font(.subheadline).lineLimit(2)
                }
                Button(resolved ? "View report" : "Review blocker", action: open)
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .accessibilityLabel("\(resolved ? "View report" : "Review blocker") for \(item.project.title)")
            }
            Spacer(minLength: 0)
        }
    }
}

struct CoordinatorBlockerQueueView: View {
    @Bindable var store: CoordinatorBlockerStore
    @Environment(AuthenticatedSession.self) private var session
    @State private var selected: CoordinatorBlockerItem?
    @State private var visibleCount = 10

    private enum Filter: CaseIterable { case all, open, resolved }
    @State private var filter: Filter = .all

    private var reports: [CoordinatorBlockerItem] {
        switch filter {
        case .all: store.items
        case .open: store.openItems
        case .resolved: store.items.filter { $0.report.status != .open }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                if session.account == nil || session.role != .coordinator {
                    ContentUnavailableView("Sign in to view escalations", systemImage: "person.crop.circle.badge.exclamationmark")
                } else if store.loading || (!store.hasLoaded && !store.failed) {
                    UfuqLoadingView("Loading escalations…").frame(maxWidth: .infinity)
                } else if store.failed {
                    ContentUnavailableView("Couldn’t load escalated blockers",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Check your cohort access and connection, then try again."))
                    Button("Try again") { Task { await load() } }.buttonStyle(UfuqPrimaryButtonStyle())
                } else if store.items.isEmpty {
                    ContentUnavailableView("No escalated blockers", systemImage: "checkmark.circle",
                        description: Text("New escalations from your authorised cohorts will appear here."))
                } else {
                    if store.namesUnavailable {
                        Label("Some student names are unavailable.", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    let items = reports
                    let openCount = store.openItems.count
                    UfuqFilterBar(
                        label: "Blocker status", selection: $filter, options: Filter.allCases,
                        title: { option in
                            switch option {
                            case .all: "All \(store.items.count)"
                            case .open: "Open \(openCount)"
                            case .resolved: "Resolved \(store.items.count - openCount)"
                            }
                        }, symbol: { option in
                            switch option {
                            case .all: "tray"
                            case .open: "flag"
                            case .resolved: "checkmark.circle"
                            }
                        }
                    )
                    .onChange(of: filter) { _, _ in visibleCount = 10 }
                    if items.isEmpty {
                        ContentUnavailableView(filter == .open ? "No open blockers" : "No resolved blockers",
                                               systemImage: "checkmark.circle")
                    } else {
                        UfuqGlassCard {
                            ForEach(Array(items.prefix(visibleCount))) { item in
                                if item.id != items.first?.id { Divider() }
                                CoordinatorBlockerActionRow(item: item, showsDetails: true) { selected = item }
                            }
                        }
                        if items.count > 10 {
                            UfuqPaginationControl(visibleCount: $visibleCount, total: items.count, pageSize: 10)
                        }
                    }
                }
            }
            .padding(UfuqTheme.spacing)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackground() }
        .workspaceScreenTitle("Escalated blockers", presentation: .pushed)
        .task(id: "\(session.account?.id ?? "")-\(session.role?.rawValue ?? "")") { await load() }
        .refreshable { await load() }
        .sheet(item: $selected, onDismiss: { Task { await load() } }) { item in
            ProjectBlockersView(projectID: item.project.id, initialReportID: item.report.id)
        }
    }

    private func load() async {
        guard let uid = session.account?.id, session.role == .coordinator else {
            store.clear()
            return
        }
        await store.load(uid: uid)
    }
}
