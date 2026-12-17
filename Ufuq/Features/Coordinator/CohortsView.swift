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

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
    @State private var reviewingProject: CoordinatorUnassignedProjectItem?
    @State private var selectedStudentRecord: CoordinatorCohortStudentRecord?
    @State private var assignmentConfirmation: SupervisorAssignmentConfirmation?
    @State private var followUpAlertMessage: String?

    init(
        previewConfig: PreviewConfig = .none,
        initialSearchText: String = "",
        pageSize: Int = 10
    ) {
        self.previewConfig = previewConfig
        self.pageSize = max(1, pageSize)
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
                matchesFilter = record.hasUnassignedProject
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

    private var hasMoreStudents: Bool {
        visibleStudents.count < filteredAndSortedStudents.count
    }

    private var sessionTaskKey: String {
        "\(authentication.account?.id ?? "none")-\(authentication.role?.rawValue ?? "none")-\(isPreview)-\(CoordinatorRefreshCenter.shared.revision)"
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                headerSection
                cohortPicker
                searchSection
                filterBarSection
                sortSection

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
            UfuqSupervisionBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Cohort")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: sessionTaskKey) {
            await loadCohorts()
        }
        .task(id: "\(sessionTaskKey)-\(selectedCohortID ?? "")") {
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
        .sheet(item: $reviewingProject) { projectItem in
            CoordinatorAssignmentReviewView(item: projectItem)
        }
        .sheet(item: $selectedStudentRecord) { record in
            CoordinatorStudentSummaryView(cohortRecord: record)
        }
        .alert(
            "Follow-up unavailable",
            isPresented: Binding(
                get: { followUpAlertMessage != nil },
                set: { if !$0 { followUpAlertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                followUpAlertMessage = nil
            }
        } message: {
            Text(followUpAlertMessage ?? "")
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

    private var cohortPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Programme", selection: $selectedProgrammeID) {
                Text("All programmes").tag(String?.none)
                ForEach(availableProgrammes) { programme in
                    Text(programme.name).tag(Optional(programme.id))
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(UfuqTheme.border, lineWidth: 1) }

            Picker("Cohort", selection: $selectedCohortID) {
                Text("All assigned cohorts").tag(String?.none)
                ForEach(filteredAvailableCohorts) { cohort in
                    Text(cohort.name).tag(Optional(cohort.id))
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(UfuqTheme.border, lineWidth: 1) }
        }
        .onChange(of: selectedProgrammeID) { _, _ in
            selectedCohortID = nil
        }
        .onChange(of: selectedCohortID) { _, _ in
            snapshot = nil
            isLoading = true
            visibleCount = pageSize
        }
    }

    private var filteredAvailableCohorts: [Cohort] {
        guard let selectedProgrammeID else { return availableCohorts }
        return availableCohorts.filter { $0.programmeID == selectedProgrammeID }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Cohort")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            if snapshot != nil || !isLoading {
                Text(headerSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if isPreview {
                Label("Preview data", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.action)
            }
        }
    }

    private var headerSubtitle: String {
        if errorMessage != nil && snapshot == nil {
            return "Cohort snapshot unavailable"
        }
        guard let snapshot else {
            return "Sign in as an authorized coordinator"
        }
        let countLabel = snapshot.studentsCount == 1
            ? "1 student"
            : "\(snapshot.studentsCount) students"
        return "\(snapshot.programmeTitle) · \(countLabel)"
    }

    // MARK: - Search

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Find a student or project")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: UfuqTheme.compactSpacing) {
                TextField("Search name, ID or project", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .accessibilityLabel("Find a student or project")

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .frame(minHeight: 46)
            .background(
                UfuqTheme.surface,
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Filter Controls

    private var filterBarSection: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: UfuqTheme.compactSpacing),
                        GridItem(.flexible(), spacing: UfuqTheme.compactSpacing)
                    ],
                    spacing: UfuqTheme.compactSpacing
                ) {
                    ForEach(CoordinatorCohortFilter.allCases) { filter in
                        filterPillButton(filter)
                    }
                }
            } else {
                HStack(spacing: 4) {
                    ForEach(CoordinatorCohortFilter.allCases) { filter in
                        filterPillButton(filter)
                    }
                }
            }
        }
        .padding(4)
        .background(
            UfuqTheme.surface,
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func filterPillButton(_ filter: CoordinatorCohortFilter) -> some View {
        let isSelected = selectedFilter == filter
        return Button {
            selectedFilter = filter
        } label: {
            Text(filterLabel(for: filter))
                .font(.caption.weight(isSelected ? .bold : .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .foregroundStyle(isSelected ? UfuqTheme.action : UfuqTheme.ink)
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(UfuqTheme.action.opacity(colorScheme == .dark ? 0.22 : 0.14))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
            count = snapshot.unassignedStudentsCount
        case .overdue:
            count = snapshot.overdueStudentsCount
        }
        return "\(filter.rawValue) (\(count))"
    }

    // MARK: - Sorting Control

    private var sortSection: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Sort by")
                .font(.caption)
                .foregroundStyle(.secondary)

            Menu {
                ForEach(CoordinatorCohortSort.allCases) { option in
                    Button {
                        selectedSort = option
                    } label: {
                        if selectedSort == option {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(selectedSort.title)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.ink)

                    Text("▾")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, UfuqTheme.contentSpacing)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .background(
                    UfuqTheme.surface,
                    in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        .strokeBorder(UfuqTheme.border, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sort by \(selectedSort.title)")
        }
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
            UfuqCard {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    ProgressView()
                    Text("Loading cohort students and projects…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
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
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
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
                        onReviewAssignment: { projectItem in
                            reviewingProject = projectItem
                        },
                        onViewStudent: {
                            selectedStudentRecord = record
                        },
                        onSendFollowUp: {
                            Task { await triggerFollowUp(for: record) }
                        }
                    )
                }

                paginationFooter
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
                description = "Every active project in your authorized cohort currently has an assigned academic supervisor."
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
        let total = filteredAndSortedStudents.count
        let shown = visibleStudents.count

        if hasMoreStudents {
            Button {
                visibleCount = min(visibleCount + pageSize, total)
            } label: {
                HStack(spacing: 4) {
                    Text("Showing \(shown) of \(total) · Load more students")
                    Image(systemName: "arrow.right")
                        .accessibilityHidden(true)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Showing \(shown) of \(total) students. Load more students.")
        } else if total > 0 {
            Text("Showing \(shown) of \(total) \(total == 1 ? "student" : "students")")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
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
    private func triggerFollowUp(for record: CoordinatorCohortStudentRecord) async {
        do {
            try await CoordinatorDashboardService().sendOverdueFollowUp(
                studentID: record.student.id,
                milestoneID: record.progressDetailItem?.milestoneID ?? ""
            )
        } catch {
            followUpAlertMessage = error.localizedDescription
        }
    }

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
            let loaded = try await CoordinatorDashboardService().fetchSnapshot(uid: account.id, cohortID: cohortID)
            guard !Task.isCancelled, currentLoadID == loadID, selectedCohortID == cohortID,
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
            if selectedProgrammeID == nil { selectedProgrammeID = availableProgrammes.first?.id }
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
    var onReviewAssignment: (CoordinatorUnassignedProjectItem) -> Void = { _ in }
    var onViewStudent: () -> Void = {}
    var onSendFollowUp: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var statusHeaderColor: Color {
        switch record.statusKind {
        case .onTrack:
            return SupervisionToneStyle.color(for: .approved, colorScheme: colorScheme)
        case .noSupervisor, .checkpointOverdue:
            return .secondary
        case .noProject, .statusUnavailable:
            return .secondary
        }
    }

    var body: some View {
        UfuqCard {
            HStack(alignment: .top, spacing: 12) {
                Text(initials)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.indigo.opacity(0.55), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Button(action: onViewStudent) {
                        Text(record.student.label)
                            .font(.headline.bold())
                            .foregroundStyle(UfuqTheme.ink)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(record.student.label), view student details")
                    Text(record.student.displayIdentifier)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)
                Label(record.statusHeaderText, systemImage: "circle.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(statusHeaderColor)
                    .labelStyle(.titleOnly)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(record.projectTitle ?? "No project assigned yet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.ink)

                Text(milestoneProgressLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            progressSegments

            Text(record.supervisorDisplay == "No supervisor assigned" ? "No supervisor yet" : "Supervisor · \(record.supervisorDisplay)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            actionArea
        }
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(statusHeaderColor)
                .frame(width: 4)
                .padding(.vertical, 8)
        }
    }

    private var initials: String {
        record.student.label.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
    }

    private var progressSegments: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(1, record.applicableMilestonesCount), id: \.self) { index in
                Capsule()
                    .fill(index < record.approvedMilestonesCount ? UfuqTheme.action : UfuqTheme.border)
                    .frame(height: 5)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var identityAndProjectLine: String {
        if let projectTitle = record.projectTitle, !projectTitle.isEmpty {
            return "\(record.student.displayIdentifier) · \(projectTitle)"
        }
        return "\(record.student.displayIdentifier) · No project assigned yet"
    }

    private var milestoneProgressLine: String {
        switch record.statusKind {
        case .noProject:
            if let programme = record.student.programme, !programme.isEmpty {
                return programme
            }
            return "Awaiting placement in an active cohort project"

        case .statusUnavailable:
            return "\(record.currentStageName) · Milestone progress not yet verified"

        case .noSupervisor, .checkpointOverdue, .onTrack:
            let approvalPart = record.applicableMilestonesCount > 0
                ? "\(record.approvedMilestonesCount)/\(record.applicableMilestonesCount) approved"
                : "No applicable stages"

            if let dueAt = record.currentDueAt,
               record.statusKind == .checkpointOverdue {
                let dueString = dueAt.formatted(.dateTime.day().month(.abbreviated))
                return "\(record.currentStageName) · \(approvalPart) · Due \(dueString)"
            }
            return "\(record.currentStageName) · \(approvalPart)"
        }
    }

    @ViewBuilder
    private var actionArea: some View {
        switch record.statusKind {
        case .noSupervisor:
            if let projectItem = record.unassignedProjectItem {
                Button {
                    onAssignSupervisor(projectItem)
                } label: {
                    Text("Assign supervisor")
                }
                .buttonStyle(SupervisionCapsuleButtonStyle(isPrimary: true))
                .padding(.top, 4)
                .accessibilityLabel("Assign supervisor for \(record.student.label)")

                secondaryLinksRow {
                    Button("Review assignment") {
                        onReviewAssignment(projectItem)
                    }
                    .buttonStyle(.plain)

                    Button("Student details") {
                        onViewStudent()
                    }
                    .buttonStyle(.plain)
                }
            } else {
                inlineTextAction(title: "View student", action: onViewStudent)
            }

        case .checkpointOverdue:
            inlineTextAction(title: "Send follow-up", action: onSendFollowUp)

            secondaryLinksRow {
                Button("Student details", action: onViewStudent)
                    .buttonStyle(.plain)

                if let detailItem = record.progressDetailItem {
                    NavigationLink {
                        CoordinatorCheckpointProgressView(
                            item: detailItem,
                            isDemo: isPreview
                        )
                    } label: {
                        Text("Checkpoint progress")
                    }
                    .buttonStyle(.plain)
                }
            }

        case .onTrack:
            if let detailItem = record.progressDetailItem {
                NavigationLink {
                    CoordinatorCheckpointProgressView(
                        item: detailItem,
                        isDemo: isPreview
                    )
                } label: {
                    HStack(spacing: 5) {
                        Text("View progress")
                        Image(systemName: "arrow.right")
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UfuqTheme.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View checkpoint progress for \(record.student.label)")
            }

            secondaryLinksRow {
                Button("Student details", action: onViewStudent)
                    .buttonStyle(.plain)
            }

        case .noProject, .statusUnavailable:
            inlineTextAction(title: "View student", action: onViewStudent)
        }
    }

    private func inlineTextAction(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "arrow.right")
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(UfuqTheme.ink)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func secondaryLinksRow<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                content()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(UfuqTheme.action)
        } else {
            HStack(spacing: UfuqTheme.spacing) {
                content()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(UfuqTheme.action)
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
    .background(UfuqSupervisionBackground())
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
    .background(UfuqSupervisionBackground())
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
    .background(UfuqSupervisionBackground())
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
