//
//  CohortsView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 12/12/2026.
//

import SwiftUI
import UfuqModels

// MARK: - Filter & Sort Options

enum CoordinatorCohortFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case needsAction = "Needs action"
    case unassigned = "Unassigned"
    case overdue = "Overdue"

    var id: String { rawValue }
}

enum CoordinatorCohortSort: String, CaseIterable, Identifiable {
    case actionPriority = "Action priority"
    case studentNameOrID = "Student name or ID"
    case projectName = "Project name"
    case checkpointDueDate = "Checkpoint due date"
    case milestoneCompletion = "Milestone completion"

    var id: String { rawValue }
    var title: String { rawValue }
}

// MARK: - Assignment Sheet Payload

private struct CohortAssignmentSelection: Identifiable {
    let id: String
    let projectItem: CoordinatorUnassignedProjectItem
    let student: CoordinatorStudentInfo
}

// MARK: - Cohort Monitoring Screen

struct CohortsView: View {
    enum PreviewConfig {
        case none
        case populated
        case emptySearch
    }

    private let previewConfig: PreviewConfig
    private let pageSize: Int
    private let presentation: WorkspacePresentation

    @Environment(AuthenticatedSession.self) private var authentication

    @State private var snapshot: CoordinatorOverviewSnapshot?
    @State private var availableCohorts: [Cohort] = []
    @State private var availableProgrammes: [Programme] = []
    @State private var selectedProgrammeID: String?
    @State private var selectedCohortID: String?
    @State private var isLoading = true
    @State private var currentLoadID = UUID()
    @State private var errorMessage: String?

    @State private var searchText: String
    @State private var selectedFilter: CoordinatorCohortFilter = .all
    @State private var selectedSort: CoordinatorCohortSort = .actionPriority
    @State private var visibleCount: Int

    @State private var assignmentSelection: CohortAssignmentSelection?
    @State private var selectedStudentRecord: CoordinatorCohortStudentRecord?
    @State private var assignmentConfirmation: SupervisorAssignmentConfirmation?

    init(
        previewConfig: PreviewConfig = .none,
        initialSearchText: String = "",
        pageSize: Int = 10,
        presentation: WorkspacePresentation = .root,
        initialCohort: Cohort? = nil
    ) {
        self.previewConfig = previewConfig
        self.pageSize = max(1, pageSize)
        self.presentation = presentation
        self._selectedProgrammeID = State(initialValue: initialCohort?.programmeID)
        self._selectedCohortID = State(initialValue: initialCohort?.id)
        self._searchText = State(initialValue: initialSearchText)
        self._visibleCount = State(initialValue: max(1, pageSize))
    }

    private var isPreview: Bool {
        previewConfig != .none
    }

    private var allCohortStudents: [CoordinatorCohortStudentRecord] {
        snapshot?.cohortStudents ?? []
    }

    private var filteredAndSortedStudents: [CoordinatorCohortStudentRecord] {
        let filtered = allCohortStudents.filter { record in
            let matchesFilter: Bool
            switch selectedFilter {
            case .all:
                matchesFilter = true
            case .needsAction:
                matchesFilter = record.needsAction
            case .unassigned:
                matchesFilter = record.student.needsAcademicSupervisor
            case .overdue:
                matchesFilter = record.hasOverdueCheckpoint
            }
            return matchesFilter && record.matchesSearch(searchText)
        }

        return sortRecords(filtered, by: selectedSort)
    }

    private var visibleStudents: [CoordinatorCohortStudentRecord] {
        Array(filteredAndSortedStudents.prefix(visibleCount))
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isPreview)-\(CoordinatorRefreshCenter.shared.revision)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isPreview {
                    Label("Preview data", systemImage: "eye")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.action)
                }
                searchSection
                filterBarSection

                if let snapshot, !snapshot.warnings.isEmpty {
                    warningsBanner(snapshot.warnings)
                }

                studentsListSection
            }
            .padding(UfuqTheme.spacing)
            .padding(.bottom, UfuqTheme.spacing * 2)
            .foregroundStyle(UfuqTheme.ink)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            WorkspaceBackground()
                .ignoresSafeArea()
        }
        .workspaceScreenTitle("Cohort", presentation: presentation)
        .task(id: sessionTaskKey) {
            await loadCohorts()
        }
        .task(id: studentTaskKey) {
            await load()
        }
        .refreshable {
            await loadCohorts()
            await load()
        }
        .onChange(of: searchText) { _, _ in
            visibleCount = pageSize
        }
        .onChange(of: selectedFilter) { _, _ in
            visibleCount = pageSize
        }
        .onChange(of: selectedSort) { _, _ in
            visibleCount = pageSize
        }
        .sheet(item: $assignmentSelection) { selection in
            CoordinatorAssignSupervisorView(
                item: selection.projectItem,
                focusStudent: selection.student,
                observedSupervisors: snapshot?.observedSupervisors ?? [],
                onAssigned: { confirmation in
                    assignmentConfirmation = confirmation
                }
            )
        }
        .navigationDestination(item: $selectedStudentRecord) { record in
            StudentDirectoryDestination(studentID: record.student.id,
                                        cohortID: selectedCohortID ?? record.student.cohortID)
        }
        .overlay {
            if let assignmentConfirmation {
                SupervisorAssignmentConfirmationOverlay(
                    confirmation: assignmentConfirmation,
                    onDone: { self.assignmentConfirmation = nil }
                )
            }
        }
    }

    private var programmeCohortIDs: Set<String>? {
        guard selectedProgrammeID != nil, selectedCohortID == nil else { return nil }
        return Set(filteredAvailableCohorts.map(\.id))
    }

    private var studentTaskKey: String {
        let scope = programmeCohortIDs?.sorted().joined(separator: ",") ?? "*"
        return "\(sessionTaskKey)/\(selectedProgrammeID ?? "")/\(selectedCohortID ?? "")/\(scope)"
    }

    private var filteredAvailableCohorts: [Cohort] {
        guard let selectedProgrammeID else { return availableCohorts }
        return availableCohorts.filter { $0.programmeID == selectedProgrammeID }
    }

    // MARK: - Search

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack(spacing: UfuqTheme.compactSpacing) {
                UfuqSearchField(title: "Search name, ID or project", text: $searchText)
                Menu {
                    Picker("Sort by", selection: $selectedSort) {
                        ForEach(CoordinatorCohortSort.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.menu)
                    Button("Reset filters", systemImage: "arrow.counterclockwise") {
                        selectedProgrammeID = nil
                        selectedCohortID = nil
                        selectedSort = .actionPriority
                        selectedFilter = .all
                    }
                } label: {
                    let scoped = selectedProgrammeID != nil || selectedCohortID != nil || selectedSort != .actionPriority
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(scoped ? UfuqTheme.action : UfuqTheme.ink)
                        .frame(width: 52, height: 52)
                        .ufuqGlass(radius: 16, tint: scoped ? UfuqTheme.accent.opacity(0.18) : nil)
                }
                .accessibilityLabel("Sort and reset filters")
            }
            AcademicFilterRow(programmes: availableProgrammes, programmeID: $selectedProgrammeID,
                              cohorts: filteredAvailableCohorts, cohortID: $selectedCohortID)
        }
        .onChange(of: selectedProgrammeID) { _, _ in
            selectedCohortID = nil
        }
        .onChange(of: studentTaskKey) { _, _ in
            visibleCount = pageSize
        }
    }

    private var filterBarSection: some View {
        UfuqFilterBar(label: "Student status", selection: $selectedFilter,
                      options: CoordinatorCohortFilter.allCases, title: filterLabel(for:),
                      symbol: { filter in
            switch filter {
            case .all: "tray"
            case .needsAction: "exclamationmark.circle"
            case .unassigned: "person.crop.circle.badge.questionmark"
            case .overdue: "calendar.badge.exclamationmark"
            }
        })
    }

    private func filterLabel(for filter: CoordinatorCohortFilter) -> String {
        guard let snapshot, !snapshot.isLoadingDetails else {
            return filter.rawValue
        }
        let count: Int
        switch filter {
        case .all:
            count = snapshot.cohortStudents.count
        case .needsAction:
            count = snapshot.needsActionStudentsCount
        case .unassigned:
            count = snapshot.cohortStudents.filter { $0.student.needsAcademicSupervisor }.count
        case .overdue:
            count = snapshot.overdueStudentsCount
        }
        return "\(filter.rawValue) \(count)"
    }

    // MARK: - Warnings

    private func warningsBanner(_ warnings: [String]) -> some View {
        UfuqCard {
            Label("Some cohort records could not be verified", systemImage: "exclamationmark.triangle")
                .font(.subheadline.weight(.semibold))

            ForEach(warnings, id: \.self) { warning in
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Student Cards List & Footer

    @ViewBuilder
    private var studentsListSection: some View {
        if isLoading && snapshot == nil {
            LazyVStack(spacing: UfuqTheme.spacing) {
                ForEach(0..<3, id: \.self) { _ in
                    StudentProgressCard(
                        name: "Student name", identifier: "Student number",
                        status: "Checkpoint status", statusColor: .secondary,
                        project: "Placement project", milestone: "Current stage",
                        approved: 0, total: 7, dueAt: nil,
                        supervisor: "Assigned supervisor", compact: true
                    ) {
                        HStack(spacing: UfuqTheme.contentSpacing) {
                            Text("Progress")
                            Text("Details")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                    }
                    .redacted(reason: .placeholder)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading cohort students")
        } else if let errorMessage, snapshot == nil {
            UfuqCard {
                Label("Unable to load cohort", systemImage: "exclamationmark.triangle")
                    .font(.headline)

                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button("Try again") {
                    Task { await load() }
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
            }
        } else if allCohortStudents.isEmpty {
            UfuqCard {
                ContentUnavailableView(
                    emptyCohortTitle,
                    systemImage: "person.3",
                    description: Text(emptyCohortDescription)
                )
            }
        } else if filteredAndSortedStudents.isEmpty {
            emptyFilteredStateCard
        } else {
            LazyVStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                ForEach(visibleStudents) { record in
                    CoordinatorCohortStudentCard(
                        record: record,
                        isPreview: isPreview,
                        onAssignSupervisor: { projectItem in
                            assignmentSelection = CohortAssignmentSelection(
                                id: "\(record.id)-\(projectItem.projectID)",
                                projectItem: projectItem,
                                student: record.student
                            )
                        },
                        onViewStudent: {
                            selectedStudentRecord = record
                        }
                    )
                }

                if filteredAndSortedStudents.count > pageSize { paginationFooter }
            }
        }
    }

    private var emptyCohortTitle: String {
        if let snapshot, snapshot.grantedCohortIDs.isEmpty && snapshot.projectsCount == 0 {
            return "No cohort access assigned"
        }
        return "No students in this cohort"
    }

    private var emptyCohortDescription: String {
        if let snapshot, snapshot.grantedCohortIDs.isEmpty && snapshot.projectsCount == 0 {
            return "No cohort grants or coordinator project assignments were found for your account."
        }
        return "Students enrolled in your authorized cohort will appear here once profiles or projects are created."
    }

    private var emptyFilteredStateCard: some View {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        let symbol: String
        let description: String

        if !trimmedQuery.isEmpty {
            title = "No matching students or projects"
            symbol = "magnifyingglass"
            description = "No cohort records matched “\(trimmedQuery)” under the \(selectedFilter.rawValue.lowercased()) filter."
        } else {
            switch selectedFilter {
            case .needsAction:
                title = "No students requiring action"
                symbol = "checkmark.circle"
                description = "All cohort projects currently have assigned supervisors and no overdue checkpoints."
            case .unassigned:
                title = "No unassigned students"
                symbol = "person.badge.shield.checkmark"
                description = "No students are waiting for a supervisor."
            case .overdue:
                title = "No overdue checkpoints"
                symbol = "calendar.badge.checkmark"
                description = "No incomplete student milestones are currently past their due date."
            case .all:
                title = "No students found"
                symbol = "person.3"
                description = "No student records are currently available."
            }
        }

        return UfuqCard {
            ContentUnavailableView(
                title,
                systemImage: symbol,
                description: Text(description)
            )

            if !trimmedQuery.isEmpty || selectedFilter != .all {
                Button("Reset search and filters") {
                    searchText = ""
                    selectedFilter = .all
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: false))
            }
        }
    }

    @ViewBuilder
    private var paginationFooter: some View {
        UfuqPaginationControl(visibleCount: $visibleCount, total: filteredAndSortedStudents.count, pageSize: pageSize)
    }

    // MARK: - Sorting Implementation

    private func sortRecords(
        _ records: [CoordinatorCohortStudentRecord],
        by sortOption: CoordinatorCohortSort
    ) -> [CoordinatorCohortStudentRecord] {
        records.sorted { lhs, rhs in
            switch sortOption {
            case .actionPriority:
                if lhs.actionPriorityRank != rhs.actionPriorityRank {
                    return lhs.actionPriorityRank < rhs.actionPriorityRank
                }
                if let lhsDue = lhs.currentDueAt, let rhsDue = rhs.currentDueAt, lhsDue != rhsDue {
                    return lhsDue < rhsDue
                }
                if (lhs.currentDueAt != nil) != (rhs.currentDueAt != nil) {
                    return lhs.currentDueAt != nil
                }
                return compareStudentsByNameOrID(lhs, rhs)

            case .studentNameOrID:
                return compareStudentsByNameOrID(lhs, rhs)

            case .projectName:
                switch (lhs.projectTitle, rhs.projectTitle) {
                case let (lTitle?, rTitle?):
                    let cmp = lTitle.localizedCaseInsensitiveCompare(rTitle)
                    if cmp != .orderedSame {
                        return cmp == .orderedAscending
                    }
                    return compareStudentsByNameOrID(lhs, rhs)
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return compareStudentsByNameOrID(lhs, rhs)
                }

            case .checkpointDueDate:
                switch (lhs.currentDueAt, rhs.currentDueAt) {
                case let (lDate?, rDate?):
                    if lDate != rDate {
                        return lDate < rDate
                    }
                    return compareStudentsByNameOrID(lhs, rhs)
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return compareStudentsByNameOrID(lhs, rhs)
                }

            case .milestoneCompletion:
                switch (lhs.completionRatio, rhs.completionRatio) {
                case let (lRatio?, rRatio?):
                    if lRatio != rRatio {
                        return lRatio > rRatio
                    }
                    if lhs.approvedMilestonesCount != rhs.approvedMilestonesCount {
                        return lhs.approvedMilestonesCount > rhs.approvedMilestonesCount
                    }
                    return compareStudentsByNameOrID(lhs, rhs)
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return compareStudentsByNameOrID(lhs, rhs)
                }
            }
        }
    }

    private func compareStudentsByNameOrID(
        _ lhs: CoordinatorCohortStudentRecord,
        _ rhs: CoordinatorCohortStudentRecord
    ) -> Bool {
        let nameCmp = lhs.student.label.localizedCaseInsensitiveCompare(rhs.student.label)
        if nameCmp != .orderedSame {
            return nameCmp == .orderedAscending
        }
        let idCmp = lhs.student.displayIdentifier.localizedCaseInsensitiveCompare(rhs.student.displayIdentifier)
        if idCmp != .orderedSame {
            return idCmp == .orderedAscending
        }
        return lhs.id < rhs.id
    }

    // MARK: - Actions & Data Loading

    @MainActor
    private func load() async {
        if isPreview {
            #if DEBUG
            snapshot = .previewPopulated
            #else
            snapshot = nil
            #endif
            errorMessage = nil
            isLoading = false
            return
        }

        let loadID = UUID()
        currentLoadID = loadID
        let cohortID = selectedCohortID
        let scope = programmeCohortIDs
        snapshot = nil
        errorMessage = nil
        isLoading = true
        defer {
            if currentLoadID == loadID { isLoading = false }
        }

        guard let account = authentication.account,
              authentication.role == .coordinator else {
            snapshot = nil
            errorMessage = "Sign in with an authorized coordinator account to view cohort students."
            return
        }

        do {
            // Partial snapshots lack milestones and can change card status and sort order.
            let loaded = try await CoordinatorDashboardService().fetchSnapshot(
                uid: account.id, cohortID: cohortID, programmeCohortIDs: scope
            )
            guard !Task.isCancelled, currentLoadID == loadID, selectedCohortID == cohortID, programmeCohortIDs == scope,
                  authentication.account?.id == account.id,
                  authentication.role == .coordinator else { return }
            snapshot = loaded
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, currentLoadID == loadID, selectedCohortID == cohortID else { return }
            snapshot = nil
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadCohorts() async {
        do {
            let catalogue = try await FirebaseAcademicAccessService().catalogue(includeInactiveCohorts: true)
            availableCohorts = catalogue.cohorts
            availableProgrammes = catalogue.programmes
        } catch {
            availableCohorts = []
        }
    }
}

// MARK: - Reusable Cohort Student Card

struct CoordinatorCohortStudentCard: View {
    let record: CoordinatorCohortStudentRecord
    let isPreview: Bool
    var onAssignSupervisor: (CoordinatorUnassignedProjectItem) -> Void = { _ in }
    var onViewStudent: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        StudentProgressCard(
            name: record.student.label,
            identifier: record.student.displayIdentifier,
            onViewStudent: onViewStudent,
            status: shortStatus,
            statusColor: SupervisionToneStyle.color(for: record.statusKind == .noSupervisor ? .review : record.statusTone, colorScheme: colorScheme),
            project: record.projectTitle ?? "No project assigned yet",
            milestone: milestoneSummary,
            approved: record.approvedMilestonesCount,
            total: record.statusKind == .statusUnavailable ? 0 : record.applicableMilestonesCount,
            dueAt: record.currentDueAt,
            compact: true,
            overdue: record.statusKind == .checkpointOverdue
        ) {
            VStack(alignment: .leading, spacing: 6) {
                if record.student.needsAcademicSupervisor {
                    Text("Supervisor pending").font(.caption).foregroundStyle(UfuqTheme.gold)
                } else if let name = record.student.academicSupervisor {
                    Text("Supervisor: \(name)").font(.caption).foregroundStyle(.secondary)
                }
                actionArea
            }
        }
    }

    private var shortStatus: String {
        switch record.statusKind {
        case .noSupervisor: "Access pending"
        case .checkpointOverdue: "Overdue"
        case .awaitingReview: "Awaiting review"
        case .onTrack: "On track"
        case .noProject: "No project"
        case .statusUnavailable: "Status unavailable"
        }
    }

    private var milestoneSummary: String {
        switch record.statusKind {
        case .noProject:
            if let programme = record.student.programme, !programme.isEmpty { return programme }
            return "Awaiting placement in an active cohort project"
        case .statusUnavailable:
            return "\(record.currentStageName) · Milestone progress not yet verified"
        default:
            return record.applicableMilestonesCount > 0 ? record.currentStageName : "No applicable stages"
        }
    }

    private var actionArea: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if let project = record.unassignedProjectItem {
                    Button("Grant access") { onAssignSupervisor(project) }
                        .buttonStyle(.borderedProminent).tint(UfuqTheme.action)
                        .foregroundStyle(UfuqTheme.onAction)
                        .accessibilityLabel("Grant supervisor access for \(record.student.label)")
                } else if let detail = record.progressDetailItem {
                    NavigationLink("Progress") {
                        CoordinatorCheckpointProgressView(item: detail, isDemo: isPreview)
                    }
                    .buttonStyle(.bordered)
                }
                Button("Details", action: onViewStudent)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Student details for \(record.student.label)")
            }
            .font(.subheadline.weight(.semibold))
            .tint(UfuqTheme.action)
            .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
        }
    }
}

// MARK: - SwiftUI Previews

#if DEBUG
#Preview("Cohort — Light Mode") {
    NavigationStack {
        CohortsView(previewConfig: .populated, pageSize: 2)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}

#Preview("Cohort — Dark Mode") {
    NavigationStack {
        CohortsView(previewConfig: .populated, pageSize: 2)
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.dark)
}

#Preview("Unassigned Student Card") {
    ScrollView {
        CoordinatorCohortStudentCard(
            record: CoordinatorOverviewSnapshot.previewPopulated.cohortStudents[0],
            isPreview: true
        )
        .padding(UfuqTheme.spacing)
    }
    .background(WorkspaceBackground())
    .preferredColorScheme(.light)
}

#Preview("Overdue Checkpoint Card") {
    ScrollView {
        CoordinatorCohortStudentCard(
            record: CoordinatorOverviewSnapshot.previewPopulated.cohortStudents[1],
            isPreview: true
        )
        .padding(UfuqTheme.spacing)
    }
    .background(WorkspaceBackground())
    .preferredColorScheme(.light)
}

#Preview("On-Track Student Card") {
    ScrollView {
        if let onTrack = CoordinatorOverviewSnapshot.previewPopulated.cohortStudents.first(where: { $0.statusKind == .onTrack }) {
            CoordinatorCohortStudentCard(
                record: onTrack,
                isPreview: true
            )
            .padding(UfuqTheme.spacing)
        }
    }
    .background(WorkspaceBackground())
    .preferredColorScheme(.light)
}

#Preview("Empty Search Results") {
    NavigationStack {
        CohortsView(
            previewConfig: .emptySearch,
            initialSearchText: "Nonexistent project",
            pageSize: 10
        )
    }
    .environment(AuthenticatedSession())
    .preferredColorScheme(.light)
}
#endif
