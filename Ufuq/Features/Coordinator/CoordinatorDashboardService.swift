//
//  CoordinatorDashboardService.swift
//  Ufuq
//
//  Created by Widad Mohamed on 11/12/2026.
//

import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

// MARK: - Cross-Tab Refresh Synchronization

@MainActor
@Observable
final class CoordinatorRefreshCenter {
    static let shared = CoordinatorRefreshCenter()
    private(set) var revision = 0

    func notifyDataDidChange() {
        revision += 1
    }
}

// MARK: - Firestore Access Document

private struct CoordinatorAccessRecord: Codable, Sendable {
    let cohortIDs: [String]
}

// MARK: - Coordinator View Models

struct CoordinatorStudentInfo: Identifiable, Hashable {
    let id: String
    let label: String
    let studentNumber: String?
    let programme: String?
    let cohortID: String?
    let contactEmail: String?
    var academicSupervisor: String? = nil
    var needsAcademicSupervisor = false

    var displayIdentifier: String {
        if let studentNumber, !studentNumber.isEmpty, studentNumber != id {
            return studentNumber
        }
        return "Not recorded"
    }
}

struct CoordinatorSupervisorCandidate: Identifiable, Hashable {
    let id: String
    let displayName: String
    let activeProjectCount: Int
}

struct CoordinatorUnassignedProjectItem: Identifiable, Hashable {
    let id: String
    let projectID: String
    let projectTitle: String
    let cohortID: String
    let projectStatusTitle: String
    let createdAt: Date
    let supportingDescription: String
    let students: [CoordinatorStudentInfo]
    let totalMilestonesCount: Int
}

struct CoordinatorOverdueCheckpointItem: Identifiable, Hashable {
    let id: String
    let milestoneID: String
    let projectID: String
    let projectTitle: String
    let cohortID: String
    let student: CoordinatorStudentInfo
    let supervisorSummary: String
    let statusBadgeText: String
    let milestoneTitle: String
    let stageName: String
    let milestoneStatusTitle: String
    let supportingDescription: String
    let instructions: String
    let dueAt: Date?
    let moodleURL: URL?
    let latestSubmission: ProgressSubmissionSummary?
    let approvedMilestones: [ApprovedMilestoneSummary]
    let approvedMilestonesCount: Int
    let applicableMilestonesCount: Int
}

enum CoordinatorActionItem: Identifiable, Hashable {
    case unassignedProject(CoordinatorUnassignedProjectItem)
    case overdueCheckpoint(CoordinatorOverdueCheckpointItem)

    var id: String {
        switch self {
        case .unassignedProject(let item):
            return "unassigned-\(item.id)"
        case .overdueCheckpoint(let item):
            return "overdue-\(item.id)"
        }
    }

    var isUnassigned: Bool {
        if case .unassignedProject = self { return true }
        return false
    }

    var isOverdue: Bool {
        if case .overdueCheckpoint = self { return true }
        return false
    }
}

// MARK: - Cohort Student Card Model

struct CoordinatorCohortStudentRecord: Identifiable, Hashable {
    enum StatusKind: Hashable {
        case noSupervisor
        case checkpointOverdue
        case awaitingReview
        case onTrack
        case completed
        case noProject
        case statusUnavailable
    }

    let id: String
    let student: CoordinatorStudentInfo
    let statusKind: StatusKind
    let statusHeaderText: String
    let statusTone: SupervisionTone
    let projectID: String?
    let projectTitle: String?
    var stageOrder: [JourneyStage] = JourneyStage.defaults
    let currentStage: JourneyStage?
    var currentStageName: String {
        currentStage?.workspaceName ?? (projectID == nil ? "Awaiting project placement" : "Journey")
    }
    let currentMilestoneTitle: String
    let currentDueAt: Date?
    let approvedMilestonesCount: Int
    let applicableMilestonesCount: Int
    let supervisorDisplay: String
    let hasUnassignedProject: Bool
    let hasOverdueCheckpoint: Bool
    let unassignedProjectItem: CoordinatorUnassignedProjectItem?
    let progressDetailItem: CoordinatorOverdueCheckpointItem?

    var needsAction: Bool {
        student.needsAcademicSupervisor || hasUnassignedProject || hasOverdueCheckpoint
    }

    var actionPriorityRank: Int {
        switch statusKind {
        case .noSupervisor:
            return 0
        case .checkpointOverdue:
            return 1
        case .noProject, .statusUnavailable:
            return 2
        case .awaitingReview, .onTrack:
            return 3
        case .completed:
            return 4
        }
    }

    var completionRatio: Double? {
        guard applicableMilestonesCount > 0 else { return nil }
        return Double(approvedMilestonesCount) / Double(applicableMilestonesCount)
    }

    func matchesSearch(_ rawQuery: String) -> Bool {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }

        if student.label.localizedCaseInsensitiveContains(query) {
            return true
        }
        if let number = student.studentNumber,
           number.localizedCaseInsensitiveContains(query) {
            return true
        }
        if student.id.localizedCaseInsensitiveContains(query) {
            return true
        }
        if let projectTitle,
           projectTitle.localizedCaseInsensitiveContains(query) {
            return true
        }
        return false
    }
}

// MARK: - Assignment Confirmation & Errors

struct SupervisorAssignmentConfirmation: Identifiable, Equatable {
    let id = UUID()
    let supervisorName: String
    let projectTitle: String
    let message: String

    static func make(
        supervisorName: String,
        studentLabel: String?,
        projectTitle: String
    ) -> SupervisorAssignmentConfirmation {
        let trimmedStudent = studentLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let message: String
        if !trimmedStudent.isEmpty {
            let possessive = trimmedStudent.lowercased().hasSuffix("s")
                ? "\(trimmedStudent)’"
                : "\(trimmedStudent)’s"
            message = "\(supervisorName) now has access to \(possessive) project."
        } else {
            message = "\(supervisorName) now has access to \(projectTitle)."
        }
        return SupervisorAssignmentConfirmation(
            supervisorName: supervisorName,
            projectTitle: projectTitle,
            message: message
        )
    }
}

enum CoordinatorAssignmentError: LocalizedError {
    case missingProject
    case missingSupervisor
    case duplicateSupervisor
    case followUpBackendUnavailable

    var errorDescription: String? {
        switch self {
        case .missingProject:
            return "Select a valid student project before assigning an academic supervisor."
        case .missingSupervisor:
            return "Select an eligible academic supervisor to continue."
        case .duplicateSupervisor:
            return "This academic supervisor is already assigned to the project."
        case .followUpBackendUnavailable:
            return "Follow-up notifications are not connected to a backend service yet. Firestore security rules restrict notification creation to trusted server events, so no reminder was sent."
        }
    }
}

// MARK: - Snapshot

struct CoordinatorOverviewSnapshot {
    let retrievedAt: Date
    let cohortSubtitle: String
    let programmeTitle: String
    let grantedCohortIDs: [String]
    let studentsCount: Int
    let projectsCount: Int
    let actionsCount: Int
    let onTrackCount: Int
    let nextCheckpointDate: Date?
    let overdueCheckpointsCount: Int
    /// Distinct students assigned to a project that currently has no academic supervisor.
    let unassignedStudentsCount: Int
    /// Distinct cohort student directory entries that have not been placed into any project yet.
    let unplacedStudentsCount: Int
    let unassignedProjectsCount: Int
    let needsActionStudentsCount: Int
    let overdueStudentsCount: Int
    let totalMilestonesCount: Int
    let actionItems: [CoordinatorActionItem]
    let cohortStudents: [CoordinatorCohortStudentRecord]
    let observedSupervisors: [CoordinatorSupervisorCandidate]
    var warnings: [String] = []
    var isLoadingDetails = false
    var previewCheckIns: [String] = []

    // Different cohorts can have different CLP structures. Compare positions, not stage IDs.
    var stageDistribution: [StudentStageBucket] {
        var buckets: [StudentStageBucket] = []
        for student in cohortStudents where student.statusKind != .statusUnavailable {
            guard student.applicableMilestonesCount > 0, let current = student.currentStage else { continue }
            for (index, stage) in student.stageOrder.enumerated() {
                if index == buckets.count {
                    buckets.append(StudentStageBucket(stage: stage))
                } else if buckets[index].stage != stage {
                    buckets[index].stage = nil
                }
                if stage == current { buckets[index].count += 1 }
            }
        }
        return buckets
    }
}

struct StudentStageBucket {
    var stage: JourneyStage?
    var count = 0
}

// MARK: - Coordinator Dashboard Service

@MainActor
final class CoordinatorDashboardService {
    static func loadMessage(for error: Error) -> String {
        let failure = error as NSError
        if failure.domain == FirestoreErrorDomain {
            switch failure.code {
            case FirestoreErrorCode.permissionDenied.rawValue:
                return "We couldn’t verify your access. Try signing in again."
            case FirestoreErrorCode.unauthenticated.rawValue:
                return "Sign in again to refresh your access."
            case FirestoreErrorCode.unavailable.rawValue, FirestoreErrorCode.deadlineExceeded.rawValue:
                return "Check your internet connection and try again."
            default:
                break
            }
        }
        return "Please try again in a moment."
    }

    private let projectService = FirebaseProjectService()

    func assignSupervisor(
        projectID: String,
        projectTitle: String,
        existingSupervisorIDs: [String] = [],
        studentLabel: String?,
        supervisor: CoordinatorSupervisorCandidate
    ) async throws -> SupervisorAssignmentConfirmation {
        let trimmedProjectID = projectID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProjectID.isEmpty else {
            throw CoordinatorAssignmentError.missingProject
        }

        let trimmedSupervisorID = supervisor.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSupervisorID.isEmpty else {
            throw CoordinatorAssignmentError.missingSupervisor
        }

        guard !existingSupervisorIDs.contains(trimmedSupervisorID) else {
            throw CoordinatorAssignmentError.duplicateSupervisor
        }

        try await projectService.setSupervisor(trimmedSupervisorID, assigned: true, to: trimmedProjectID)
        return .make(supervisorName: supervisor.displayName, studentLabel: studentLabel, projectTitle: projectTitle)
    }

    func sendOverdueFollowUp(
        studentID: String,
        milestoneID: String
    ) async throws {
        // /users/{uid}/notifications only permits owner readAt updates; notification creation
        // requires a trusted server operation.
        throw CoordinatorAssignmentError.followUpBackendUnavailable
    }

    func fetchSnapshot(
        uid: String,
        cohortID: String? = nil,
        programmeCohortIDs: Set<String>? = nil,
        publish: (CoordinatorOverviewSnapshot) -> Void = { _ in }
    ) async throws -> CoordinatorOverviewSnapshot {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }

        let availableCohorts = try await fetchGrantedCohorts(uid: uid)
        let grantedCohorts = availableCohorts.filter { id in
            (cohortID == nil || cohortID == id) && (programmeCohortIDs?.contains(id) ?? true)
        }
        var warnings: [String] = []

        var projectsByID: [String: Project] = [:]
        for cohortID in grantedCohorts {
            try Task.checkCancellation()
            let cohortProjects = try await fetchProjects(forCohort: cohortID)
            for project in cohortProjects {
                projectsByID[project.id] = project
            }
        }

        let projects = projectsByID.values.sorted { $0.createdAt > $1.createdAt }

        // Cohort enrolment starts before placement. Keep existing project members visible too.
        var profilesByStudentID: [String: CoordinatorStudentInfo] = [:]
        for cohortID in grantedCohorts {
            try Task.checkCancellation()
            do {
                let projectStudentIDs = Set(projects.filter { $0.cohortID == cohortID }.flatMap(\.studentIDs))
                let service = FirebaseAcademicAccessService()
                let enrolledIDs: Set<String>
                var names: [String: String]?
                do {
                    let plan = try await service.supervisionPlan(cohortID: cohortID)
                    enrolledIDs = plan.enrolled
                    names = plan.supervisors
                } catch {
                    try Task.checkCancellation()
                    warnings.append("Academic supervision could not be refreshed for this cohort.")
                    enrolledIDs = try await service.activeMemberIDs(cohortID: cohortID, role: .student)
                }
                let profiles = try await fetchDirectoryStudents(studentIDs: projectStudentIDs.union(enrolledIDs), cohortID: cohortID)
                for var profile in profiles {
                    if enrolledIDs.contains(profile.id), let names {
                        profile.academicSupervisor = names[profile.id]
                        profile.needsAcademicSupervisor = names[profile.id] == nil
                    }
                    profilesByStudentID[profile.id] = profile
                }
            } catch {
                try Task.checkCancellation()
                warnings.append("Cohort \(cohortID): student directory entries could not be loaded.")
            }
        }

        // Publish initial project + cohort skeleton while memberships, milestones and submissions load.
        var allMilestones: [Milestone] = []
        var decisions: [PartnerProjectDecision] = []
        var membershipStudentIDsByProject: [String: Set<String>] = [:]
        var latestSubmissionsByMilestone: [String: ProgressSubmission] = [:]
        var loadingProjectIDs = Set(projects.map(\.id))
        var unavailableMilestoneProjectIDs: Set<String> = []

        let initial = buildSnapshot(
            retrievedAt: Date(),
            grantedCohorts: grantedCohorts,
            projects: projects,
            membershipStudentIDsByProject: membershipStudentIDsByProject,
            profilesByID: profilesByStudentID,
            milestones: [],
            latestSubmissions: [:],
            loadingProjectIDs: loadingProjectIDs,
            unavailableProjectIDs: unavailableMilestoneProjectIDs,
            warnings: warnings
        )
        publish(initial)

        // 3. Load memberships, milestones and submitted revisions per authorized project.
        for project in projects {
            try Task.checkCancellation()

            do {
                let memberships = try await fetchProjectMemberships(projectID: project.id)
                let studentIDs = Set(memberships.map(\.studentID))
                membershipStudentIDsByProject[project.id] = studentIDs
                let missingIDs = studentIDs.subtracting(profilesByStudentID.keys)
                if !missingIDs.isEmpty {
                    do {
                        let profiles = try await fetchDirectoryStudents(studentIDs: missingIDs, cohortID: project.cohortID)
                        for profile in profiles {
                            profilesByStudentID[profile.id] = profile
                        }
                    } catch {
                        try Task.checkCancellation()
                        warnings.append("\(project.title): some student names could not be loaded.")
                    }
                }
            } catch {
                try Task.checkCancellation()
                warnings.append("\(project.title): project memberships could not be verified.")
            }

            do {
                let projectMilestones = try await projectService.milestones(
                    projectID: project.id,
                    uid: uid,
                    role: .coordinator
                )
                allMilestones.append(contentsOf: projectMilestones)
                do {
                    decisions += try await projectService.partnerDecisions(for: projectMilestones)
                } catch {
                    try Task.checkCancellation()
                    unavailableMilestoneProjectIDs.insert(project.id)
                    warnings.append("\(project.title): partner approvals could not be verified.")
                }
            } catch {
                try Task.checkCancellation()
                unavailableMilestoneProjectIDs.insert(project.id)
                warnings.append("\(project.title): milestones could not be loaded.")
            }

            do {
                let submissions = try await fetchSubmittedRevisions(projectID: project.id)
                for submission in submissions {
                    if submission.version > (latestSubmissionsByMilestone[submission.milestoneID]?.version ?? -1) {
                        latestSubmissionsByMilestone[submission.milestoneID] = submission
                    }
                }
            } catch {
                try Task.checkCancellation()
                warnings.append("\(project.title): submission details could not be loaded.")
            }

            loadingProjectIDs.remove(project.id)
            try Task.checkCancellation()

            publish(
                buildSnapshot(
                    retrievedAt: Date(),
                    grantedCohorts: grantedCohorts,
                    projects: projects,
                    membershipStudentIDsByProject: membershipStudentIDsByProject,
                    profilesByID: profilesByStudentID,
                    milestones: allMilestones,
                    partnerDecisions: decisions,
                    latestSubmissions: latestSubmissionsByMilestone,
                    loadingProjectIDs: loadingProjectIDs,
                    unavailableProjectIDs: unavailableMilestoneProjectIDs,
                    warnings: warnings
                )
            )
        }

        return buildSnapshot(
            retrievedAt: Date(),
            grantedCohorts: grantedCohorts,
            projects: projects,
            membershipStudentIDsByProject: membershipStudentIDsByProject,
            profilesByID: profilesByStudentID,
            milestones: allMilestones,
            partnerDecisions: decisions,
            latestSubmissions: latestSubmissionsByMilestone,
            loadingProjectIDs: [],
            unavailableProjectIDs: unavailableMilestoneProjectIDs,
            warnings: warnings
        )
    }

    // MARK: - Firestore Queries

    private func fetchGrantedCohorts(uid: String) async throws -> [String] {
        let catalogue = try await FirebaseAcademicAccessService().catalogue(includeInactiveCohorts: true)
        return catalogue.cohorts.sorted {
            if $0.isActive != $1.isActive { return $0.isActive }
            return $0.id < $1.id
        }.map(\.id)
    }

    private func fetchProjects(forCohort cohortID: String) async throws -> [Project] {
        let result = try await Firestore.firestore()
            .collection("projects")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)

        return try result.documents.map { document in
            let project = try document.data(as: Project.self)
            guard project.id == document.documentID,
                  project.cohortID == cohortID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return project
        }
    }

    private func fetchProjectMemberships(projectID: String) async throws -> [ProjectMembership] {
        let result = try await Firestore.firestore()
            .collection("projectMemberships")
            .whereField("projectID", isEqualTo: projectID)
            .getDocuments(source: .server)

        return try result.documents.map { document in
            let membership = try document.data(as: ProjectMembership.self)
            guard membership.id == document.documentID,
                  membership.projectID == projectID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return membership
        }
    }

    private func fetchDirectoryStudents(studentIDs: Set<String>, cohortID: String) async throws -> [CoordinatorStudentInfo] {
        guard !studentIDs.isEmpty else { return [] }
        let entries = try await FirebaseAcademicAccessService().academicDirectory(cohortID: cohortID, role: .student)
        var programmes = [String: String]()
        var students = [CoordinatorStudentInfo]()
        for entry in entries where studentIDs.contains(entry.id) {
            if programmes[entry.programmeID] == nil {
                let programme = try await Firestore.firestore().collection("programmes")
                    .document(entry.programmeID).getDocument(source: .server)
                programmes[entry.programmeID] = programme.get("name") as? String ?? entry.programmeID
            }
            students.append(CoordinatorStudentInfo(
                id: entry.id, label: entry.displayName, studentNumber: entry.universityStudentNumber,
                programme: programmes[entry.programmeID], cohortID: cohortID, contactEmail: entry.email
            ))
        }
        return students
    }

    private func fetchSubmittedRevisions(projectID: String) async throws -> [ProgressSubmission] {
        let result = try await Firestore.firestore()
            .collection("progressSubmissions")
            .whereField("projectID", isEqualTo: projectID)
            .getDocuments(source: .server)

        return try result.documents.compactMap { document in
            guard let submittedAt = document.data()["submittedAt"],
                  !(submittedAt is NSNull) else {
                return nil
            }
            let submission = try document.data(as: ProgressSubmission.self)
            guard submission.id == document.documentID,
                  submission.projectID == projectID,
                  submission.submittedAt != nil else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            return submission
        }
    }

    // MARK: - Snapshot & Statistics Calculation

    private func buildSnapshot(
        retrievedAt: Date,
        grantedCohorts: [String],
        projects: [Project],
        membershipStudentIDsByProject: [String: Set<String>],
        profilesByID: [String: CoordinatorStudentInfo],
        milestones: [Milestone],
        partnerDecisions: [PartnerProjectDecision] = [],
        latestSubmissions: [String: ProgressSubmission],
        loadingProjectIDs: Set<String>,
        unavailableProjectIDs: Set<String>,
        warnings: [String]
    ) -> CoordinatorOverviewSnapshot {
        let now = retrievedAt

        // Exclude cancelled projects from active cohort counts.
        let monitoredProjects = projects.filter { $0.status != .cancelled }
        let monitoredProjectIDs = Set(monitoredProjects.map(\.id))
        let projectsByID = Dictionary(uniqueKeysWithValues: monitoredProjects.map { ($0.id, $0) })

        let monitoredMilestones = milestones.filter { monitoredProjectIDs.contains($0.projectID) }
        let milestonesByProject = Dictionary(grouping: monitoredMilestones, by: \.projectID)
        let milestonesByProjectAndStudent = Dictionary(grouping: monitoredMilestones) {
            "\($0.projectID)#\($0.studentID)"
        }

        // Resolve participating student IDs per project from both project.studentIDs and projectMemberships.
        var participantIDsByProject: [String: [String]] = [:]
        for project in monitoredProjects {
            var seen: Set<String> = []
            var ordered: [String] = []
            for id in project.studentIDs where seen.insert(id).inserted {
                ordered.append(id)
            }
            for id in (membershipStudentIDsByProject[project.id] ?? []).sorted() where seen.insert(id).inserted {
                ordered.append(id)
            }
            participantIDsByProject[project.id] = ordered
        }

        let projectStudentIDs = Set(participantIDsByProject.values.flatMap { $0 })
        let profileStudentIDs = Set(profilesByID.keys)
        let allStudentIDs = profileStudentIDs.union(projectStudentIDs)

        // Active projects missing an assigned academic supervisor.
        let unassignedProjects = monitoredProjects
            .filter { $0.status == .active && $0.supervisorIDs.isEmpty }
            .sorted {
                if $0.createdAt != $1.createdAt {
                    return $0.createdAt < $1.createdAt
                }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }

        // Keep "projects without supervisors" distinct from "students without projects":
        // 1. studentsInUnassignedProjects: students assigned to an active project that has no supervisor.
        // 2. unplacedCohortStudents: cohort student directory entries not yet assigned to any non-cancelled project.
        let studentsInUnassignedProjects = Set(
            unassignedProjects.flatMap { participantIDsByProject[$0.id] ?? $0.studentIDs }
        )
        let unplacedCohortStudents = allStudentIDs.subtracting(projectStudentIDs)

        // Only the current stage can require action; submitted stages await review.
        let currentByStudentProject = milestonesByProjectAndStudent.compactMapValues {
            JourneyTimeline(milestones: $0, partnerDecisions: partnerDecisions).current
        }
        let overdueMilestones = currentByStudentProject.values
            .filter { $0.isSubmissionOverdue(at: now) }
            .sorted { lhs, rhs in
                let lhsDue = lhs.dueAt ?? .distantFuture
                let rhsDue = rhs.dueAt ?? .distantFuture
                if lhsDue != rhsDue {
                    return lhsDue < rhsDue
                }
                let lhsProject = projectsByID[lhs.projectID]?.title ?? ""
                let rhsProject = projectsByID[rhs.projectID]?.title ?? ""
                if lhsProject != rhsProject {
                    return lhsProject.localizedCaseInsensitiveCompare(rhsProject) == .orderedAscending
                }
                return lhs.studentID < rhs.studentID
            }

        // Next upcoming checkpoint: earliest future (or today) dueAt among unapproved applicable milestones.
        let nextCheckpointDate = monitoredMilestones
            .filter { milestone in
                guard milestone.status != .approved,
                      milestone.status != .notApplicable,
                      let dueAt = milestone.dueAt else {
                    return false
                }
                return dueAt >= now
            }
            .compactMap(\.dueAt)
            .min()

        // Build unassigned project items once for reuse across Overview action queue and Cohort cards.
        var unassignedProjectItemByID: [String: CoordinatorUnassignedProjectItem] = [:]
        let unassignedActionItems: [CoordinatorActionItem] = unassignedProjects.map { project in
            let participants = participantIDsByProject[project.id] ?? project.studentIDs
            let studentInfos = participants.map { makeStudentInfo(studentID: $0, profilesByID: profilesByID) }
            let description: String
            switch studentInfos.count {
            case 0:
                description = "Grant project access to a supervisor"
            case 1:
                description = "1 student is waiting for supervisor access"
            default:
                description = "\(studentInfos.count)-student team is waiting for supervisor access"
            }

            let item = CoordinatorUnassignedProjectItem(
                id: project.id,
                projectID: project.id,
                projectTitle: project.title,
                cohortID: project.cohortID,
                projectStatusTitle: project.status.rawValue.capitalized,
                createdAt: project.createdAt,
                supportingDescription: description,
                students: studentInfos,
                totalMilestonesCount: milestonesByProject[project.id]?.count ?? 0
            )
            unassignedProjectItemByID[project.id] = item
            return .unassignedProject(item)
        }

        let overdueActionItems: [CoordinatorActionItem] = overdueMilestones.compactMap { milestone in
            guard let dueAt = milestone.dueAt else { return nil }
            let project = projectsByID[milestone.projectID]
            let item = makeProgressDetailItem(
                milestone: milestone,
                dueAt: dueAt,
                statusBadgeText: "OVERDUE",
                project: project,
                profilesByID: profilesByID,
                milestonesByProjectAndStudent: milestonesByProjectAndStudent,
                latestSubmissions: latestSubmissions
            )
            return .overdueCheckpoint(item)
        }

        // Build one Cohort student record per distinct authorized student (zero double-counting).
        let cohortStudents = buildCohortStudentRecords(
            currentByStudentProject: currentByStudentProject,
            allStudentIDs: allStudentIDs,
            monitoredProjects: monitoredProjects,
            participantIDsByProject: participantIDsByProject,
            unassignedProjectItemByID: unassignedProjectItemByID,
            profilesByID: profilesByID,
            milestonesByProjectAndStudent: milestonesByProjectAndStudent,
            latestSubmissions: latestSubmissions,
            loadingProjectIDs: loadingProjectIDs,
            unavailableProjectIDs: unavailableProjectIDs,
            now: now
        )

        let onTrackCount = cohortStudents.filter {
            $0.statusKind == .onTrack || $0.statusKind == .completed
        }.count
        let needsActionStudentsCount = cohortStudents.filter(\.needsAction).count
        let overdueStudentsCount = cohortStudents.filter(\.hasOverdueCheckpoint).count

        let actionItems = unassignedActionItems + overdueActionItems
        let observedSupervisors = Self.extractObservedSupervisors(from: monitoredProjects)
        let cohortSubtitle = Self.makeCohortSubtitle(
            grantedCohorts: grantedCohorts,
            projects: monitoredProjects
        )
        let programmeTitle = Self.makeProgrammeTitle(
            profilesByID: profilesByID,
            grantedCohorts: grantedCohorts,
            projects: monitoredProjects
        )

        return CoordinatorOverviewSnapshot(
            retrievedAt: retrievedAt,
            cohortSubtitle: cohortSubtitle,
            programmeTitle: programmeTitle,
            grantedCohortIDs: grantedCohorts,
            studentsCount: allStudentIDs.count,
            projectsCount: monitoredProjects.count,
            actionsCount: actionItems.count,
            onTrackCount: onTrackCount,
            nextCheckpointDate: nextCheckpointDate,
            overdueCheckpointsCount: overdueMilestones.count,
            unassignedStudentsCount: studentsInUnassignedProjects.count,
            unplacedStudentsCount: unplacedCohortStudents.count,
            unassignedProjectsCount: unassignedProjects.count,
            needsActionStudentsCount: needsActionStudentsCount,
            overdueStudentsCount: overdueStudentsCount,
            totalMilestonesCount: monitoredMilestones.count,
            actionItems: actionItems,
            cohortStudents: cohortStudents,
            observedSupervisors: observedSupervisors,
            warnings: Array(Set(warnings)).sorted(),
            isLoadingDetails: !loadingProjectIDs.isEmpty
        )
    }

    // MARK: - Cohort Student Record Construction

    private func buildCohortStudentRecords(
        currentByStudentProject: [String: Milestone],
        allStudentIDs: Set<String>,
        monitoredProjects: [Project],
        participantIDsByProject: [String: [String]],
        unassignedProjectItemByID: [String: CoordinatorUnassignedProjectItem],
        profilesByID: [String: CoordinatorStudentInfo],
        milestonesByProjectAndStudent: [String: [Milestone]],
        latestSubmissions: [String: ProgressSubmission],
        loadingProjectIDs: Set<String>,
        unavailableProjectIDs: Set<String>,
        now: Date
    ) -> [CoordinatorCohortStudentRecord] {
        var projectsByStudentID: [String: [Project]] = [:]
        for project in monitoredProjects {
            for studentID in participantIDsByProject[project.id] ?? project.studentIDs {
                projectsByStudentID[studentID, default: []].append(project)
            }
        }

        return allStudentIDs.map { studentID in
            let studentInfo = makeStudentInfo(studentID: studentID, profilesByID: profilesByID)
            let studentProjects = projectsByStudentID[studentID] ?? []

            // Student exists in cohort studentProfiles but has no project placement yet.
            guard !studentProjects.isEmpty else {
                return CoordinatorCohortStudentRecord(
                    id: studentID,
                    student: studentInfo,
                    statusKind: .noProject,
                    statusHeaderText: "NO PROJECT ASSIGNED",
                    statusTone: .neutral,
                    projectID: nil,
                    projectTitle: nil,
                    currentStage: nil,
                    currentMilestoneTitle: "No project assigned yet",
                    currentDueAt: nil,
                    approvedMilestonesCount: 0,
                    applicableMilestonesCount: 0,
                    supervisorDisplay: "Pending project placement",
                    hasUnassignedProject: false,
                    hasOverdueCheckpoint: false,
                    unassignedProjectItem: nil,
                    progressDetailItem: nil
                )
            }

            // Check across all of this student's non-cancelled projects so multi-project edge cases never hide an issue.
            let unassignedProject = studentProjects.first { $0.status == .active && $0.supervisorIDs.isEmpty }
            let hasUnassignedProject = unassignedProject != nil

            var allOverdueForStudent: [(Project, Milestone)] = []
            for project in studentProjects where project.status == .active {
                let key = "\(project.id)#\(studentID)"
                if let milestone = currentByStudentProject[key],
                   milestone.isSubmissionOverdue(at: now) {
                    allOverdueForStudent.append((project, milestone))
                }
            }
            allOverdueForStudent.sort {
                ($0.1.dueAt ?? .distantFuture) < ($1.1.dueAt ?? .distantFuture)
            }
            let hasOverdueCheckpoint = !allOverdueForStudent.isEmpty

            // Choose primary project to display on the card: unassigned active project -> project with earliest overdue milestone -> newest active project.
            let primaryProject: Project = unassignedProject
                ?? allOverdueForStudent.first?.0
                ?? studentProjects.first(where: { $0.status == .active })
                ?? studentProjects[0]

            let primaryKey = "\(primaryProject.id)#\(studentID)"
            let studentMilestones = (milestonesByProjectAndStudent[primaryKey] ?? [])
                .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
            let applicable = studentMilestones.filter { $0.status != .notApplicable }
            let approved = applicable.filter { $0.status == .approved }

            let orderedStages = Self.orderedStages(studentMilestones)
            let focusMilestone = currentByStudentProject[primaryKey]
              ?? orderedStages.last { $0.status == .approved }
            let isProjectUnverified = loadingProjectIDs.contains(primaryProject.id)
                || unavailableProjectIDs.contains(primaryProject.id)

            let statusKind: CoordinatorCohortStudentRecord.StatusKind
            let statusHeaderText: String
            let statusTone: SupervisionTone

            if hasUnassignedProject {
                statusKind = .noSupervisor
                statusHeaderText = "ACCESS PENDING"
                statusTone = .attention
            } else if focusMilestone?.status == .pendingReview {
                statusKind = .awaitingReview
                statusHeaderText = "AWAITING REVIEW"
                statusTone = .review
            } else if hasOverdueCheckpoint {
                statusKind = .checkpointOverdue
                statusHeaderText = "CHECKPOINT OVERDUE"
                statusTone = .attention
            } else if isProjectUnverified {
                statusKind = .statusUnavailable
                statusHeaderText = loadingProjectIDs.contains(primaryProject.id)
                    ? "CHECKING MILESTONES"
                    : "STATUS UNAVAILABLE"
                statusTone = .neutral
            } else if primaryProject.status == .completed {
                statusKind = .completed
                statusHeaderText = "COMPLETED"
                statusTone = .approved
            } else {
                statusKind = .onTrack
                statusHeaderText = "ON TRACK"
                statusTone = .approved
            }

            let detailMilestone = allOverdueForStudent.first?.1 ?? focusMilestone
            let detailProject = allOverdueForStudent.first?.0 ?? primaryProject
            let detailDueAt = statusKind == .completed ? nil : detailMilestone?.dueAt
            let detailItem = detailMilestone.map { milestone in
                makeProgressDetailItem(
                    milestone: milestone,
                    dueAt: detailDueAt,
                    statusBadgeText: statusHeaderText,
                    project: detailProject,
                    profilesByID: profilesByID,
                    milestonesByProjectAndStudent: milestonesByProjectAndStudent,
                    latestSubmissions: latestSubmissions
                )
            } ?? makeProjectOnlyDetailItem(
                student: studentInfo,
                project: primaryProject,
                statusBadgeText: statusHeaderText,
                approvedCount: approved.count,
                applicableCount: applicable.count
            )

            return CoordinatorCohortStudentRecord(
                id: studentID,
                student: studentInfo,
                statusKind: statusKind,
                statusHeaderText: statusHeaderText,
                statusTone: statusTone,
                projectID: primaryProject.id,
                projectTitle: primaryProject.title,
                stageOrder: orderedStages.map(\.stage),
                currentStage: focusMilestone?.stage,
                currentMilestoneTitle: statusKind == .completed
                    ? "Placement complete"
                    : (focusMilestone?.stage.workspaceTitle ?? "No milestones assigned"),
                currentDueAt: statusKind == .completed
                    ? nil
                    : (allOverdueForStudent.first?.1 ?? focusMilestone)?.dueAt,
                approvedMilestonesCount: approved.count,
                applicableMilestonesCount: applicable.count,
                supervisorDisplay: Self.makeSupervisorSummary(for: primaryProject),
                hasUnassignedProject: hasUnassignedProject,
                hasOverdueCheckpoint: hasOverdueCheckpoint,
                unassignedProjectItem: unassignedProject.flatMap { unassignedProjectItemByID[$0.id] },
                progressDetailItem: detailItem
            )
        }
        .sorted { lhs, rhs in
            if lhs.actionPriorityRank != rhs.actionPriorityRank {
                return lhs.actionPriorityRank < rhs.actionPriorityRank
            }
            let lhsDue = lhs.currentDueAt ?? .distantFuture
            let rhsDue = rhs.currentDueAt ?? .distantFuture
            if lhsDue != rhsDue {
                return lhsDue < rhsDue
            }
            let cmp = lhs.student.label.localizedCaseInsensitiveCompare(rhs.student.label)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhs.id < rhs.id
        }
    }

    private static func orderedStages(_ milestones: [Milestone]) -> [Milestone] {
        // Use the assigned CLP order. Legacy records may only have deadlines or standard stage IDs.
        let indexed = milestones.allSatisfy { $0.stageIndex != nil }
        let dated = milestones.allSatisfy { $0.dueAt != nil }
        let sorted = milestones.sorted { lhs, rhs in
            if indexed, let a = lhs.stageIndex, let b = rhs.stageIndex, a != b { return a < b }
            if dated, let a = lhs.dueAt, let b = rhs.dueAt, a != b { return a < b }
            let a = JourneyStage.defaults.firstIndex(of: lhs.stage) ?? Int.max
            let b = JourneyStage.defaults.firstIndex(of: rhs.stage) ?? Int.max
            return a == b ? lhs.id < rhs.id : a < b
        }
        var seen = Set<JourneyStage>()
        return sorted.filter { seen.insert($0.stage).inserted }
    }

    private func makeProgressDetailItem(
        milestone: Milestone,
        dueAt: Date?,
        statusBadgeText: String,
        project: Project?,
        profilesByID: [String: CoordinatorStudentInfo],
        milestonesByProjectAndStudent: [String: [Milestone]],
        latestSubmissions: [String: ProgressSubmission]
    ) -> CoordinatorOverdueCheckpointItem {
        let projectTitle = project?.title ?? "Assigned project"
        let cohortID = project?.cohortID ?? ""
        let studentInfo = makeStudentInfo(studentID: milestone.studentID, profilesByID: profilesByID)

        let studentKey = "\(milestone.projectID)#\(milestone.studentID)"
        let studentMilestones = milestonesByProjectAndStudent[studentKey] ?? []
        let applicable = studentMilestones.filter { $0.status != .notApplicable }
        let approved = applicable.filter { $0.status == .approved }
        let approvedSummaries = approved
            .sorted { ($0.approvedAt ?? $0.dueAt ?? .distantPast) > ($1.approvedAt ?? $1.dueAt ?? .distantPast) }
            .map {
                ApprovedMilestoneSummary(
                    id: $0.id,
                    title: $0.stage.workspaceTitle,
                    stageName: $0.stage.workspaceName,
                    approvedAt: $0.approvedAt,
                    dueAt: $0.dueAt
                )
            }

        let submissionSummary = Self.makeSubmissionSummary(latestSubmissions[milestone.id])
        let supporting: String
        if let dueAt {
            let dueFormatted = dueAt.formatted(.dateTime.day().month(.abbreviated))
            supporting = "\(milestone.stage.workspaceTitle) · Due \(dueFormatted) · \(milestone.status.workspaceTitle)"
        } else {
            supporting = "\(milestone.stage.workspaceTitle) · \(milestone.status.workspaceTitle)"
        }

        return CoordinatorOverdueCheckpointItem(
            id: milestone.id,
            milestoneID: milestone.id,
            projectID: milestone.projectID,
            projectTitle: projectTitle,
            cohortID: cohortID,
            student: studentInfo,
            supervisorSummary: Self.makeSupervisorSummary(for: project),
            statusBadgeText: statusBadgeText,
            milestoneTitle: milestone.stage.workspaceTitle,
            stageName: milestone.stage.workspaceName,
            milestoneStatusTitle: milestone.status.workspaceTitle,
            supportingDescription: supporting,
            instructions: milestone.instructions,
            dueAt: dueAt,
            moodleURL: Self.validHTTPSURL(milestone.moodleURL),
            latestSubmission: submissionSummary,
            approvedMilestones: approvedSummaries,
            approvedMilestonesCount: approved.count,
            applicableMilestonesCount: applicable.count
        )
    }

    private func makeProjectOnlyDetailItem(
        student: CoordinatorStudentInfo,
        project: Project,
        statusBadgeText: String,
        approvedCount: Int,
        applicableCount: Int
    ) -> CoordinatorOverdueCheckpointItem {
        CoordinatorOverdueCheckpointItem(
            id: "\(project.id)#\(student.id)",
            milestoneID: "",
            projectID: project.id,
            projectTitle: project.title,
            cohortID: project.cohortID,
            student: student,
            supervisorSummary: Self.makeSupervisorSummary(for: project),
            statusBadgeText: statusBadgeText,
            milestoneTitle: "No milestones assigned yet",
            stageName: "Project",
            milestoneStatusTitle: project.status.rawValue.capitalized,
            supportingDescription: "No milestones have been instantiated for this student yet.",
            instructions: "",
            dueAt: nil,
            moodleURL: nil,
            latestSubmission: nil,
            approvedMilestones: [],
            approvedMilestonesCount: approvedCount,
            applicableMilestonesCount: applicableCount
        )
    }

    // MARK: - Formatting Helpers

    private func makeStudentInfo(
        studentID: String,
        profilesByID: [String: CoordinatorStudentInfo]
    ) -> CoordinatorStudentInfo {
        if let info = profilesByID[studentID] { return info }
        return CoordinatorStudentInfo(
            id: studentID,
            label: "Student",
            studentNumber: nil,
            programme: nil,
            cohortID: nil,
            contactEmail: nil
        )
    }

    private static func makeProgrammeTitle(
        profilesByID: [String: CoordinatorStudentInfo],
        grantedCohorts: [String],
        projects: [Project]
    ) -> String {
        let programmes = Array(
            Set(
                profilesByID.values
                    .map { ($0.programme ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            )
        ).sorted()

        if programmes.count == 1, let single = programmes.first {
            return single
        }
        if programmes.count > 1 {
            return "\(programmes.count) programmes"
        }
        if grantedCohorts.count == 1, let singleCohort = grantedCohorts.first {
            return singleCohort
        }
        let projectCohorts = Array(Set(projects.map(\.cohortID).filter { !$0.isEmpty })).sorted()
        if projectCohorts.count == 1, let singleProjectCohort = projectCohorts.first {
            return singleProjectCohort
        }
        return "Assigned cohort"
    }

    private static func makeCohortSubtitle(
        grantedCohorts: [String],
        projects: [Project]
    ) -> String {
        let projectCohorts = Array(Set(projects.map(\.cohortID).filter { !$0.isEmpty })).sorted()
        let activeCohorts = grantedCohorts.isEmpty ? projectCohorts : grantedCohorts

        if activeCohorts.isEmpty {
            return "Assigned cohorts · Monitoring and assignments"
        }
        if activeCohorts.count == 1, let single = activeCohorts.first {
            return "\(single) · Monitoring and assignments"
        }
        if activeCohorts.count == 2 {
            return "\(activeCohorts[0]), \(activeCohorts[1]) · Monitoring and assignments"
        }
        return "\(activeCohorts.count) cohorts · Monitoring and assignments"
    }

    private static func makeSupervisorSummary(for project: Project?) -> String {
        guard let project, !project.supervisorIDs.isEmpty else {
            return "Unassigned"
        }
        let labels = project.supervisorIDs.map { uid in
            project.supervisorDisplayName(for: uid) ?? "Supervisor · \(String(uid.prefix(6)))"
        }
        return labels.joined(separator: ", ")
    }

    private static func extractObservedSupervisors(
        from projects: [Project]
    ) -> [CoordinatorSupervisorCandidate] {
        var namesByUID: [String: String] = [:]
        var activeCountsByUID: [String: Int] = [:]

        for project in projects {
            for uid in Set(project.supervisorIDs) {
                if project.status == .active {
                    activeCountsByUID[uid, default: 0] += 1
                } else if activeCountsByUID[uid] == nil {
                    activeCountsByUID[uid] = 0
                }
                if namesByUID[uid] == nil, let resolved = project.supervisorDisplayName(for: uid) {
                    namesByUID[uid] = resolved
                }
            }
        }

        return activeCountsByUID.keys.map { uid in
            CoordinatorSupervisorCandidate(
                id: uid,
                displayName: namesByUID[uid] ?? "Supervisor · \(String(uid.prefix(6)))",
                activeProjectCount: activeCountsByUID[uid, default: 0]
            )
        }
        .sorted { lhs, rhs in
            if lhs.activeProjectCount != rhs.activeProjectCount {
                return lhs.activeProjectCount < rhs.activeProjectCount
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private static func makeSubmissionSummary(
        _ submission: ProgressSubmission?
    ) -> ProgressSubmissionSummary? {
        guard let submission, let submittedAt = submission.submittedAt else { return nil }
        return ProgressSubmissionSummary(
            version: submission.version,
            completedWork: submission.completedWork,
            nextAction: submission.nextAction,
            individualContribution: submission.individualContribution,
            evidenceFiles: submission.evidence.map {
                EvidenceFileSummary(id: $0.id, fileName: $0.fileName, byteCount: $0.byteCount)
            },
            imageCount: submission.images.count,
            submittedAt: submittedAt
        )
    }


    private static func validHTTPSURL(_ url: URL?) -> URL? {
        guard let url, url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}

// MARK: - Xcode Preview Fixtures

#if DEBUG
extension CoordinatorOverviewSnapshot {
    static var previewPopulated: CoordinatorOverviewSnapshot {
        let calendar = Calendar(identifier: .gregorian)
        let snapshotDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 19)) ?? Date()
        let nextCheckpoint = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22)) ?? Date()
        let overdueOct16 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 16)) ?? Date()
        let overdueOct18 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 18)) ?? Date()
        let createdDate = calendar.date(from: DateComponents(year: 2026, month: 9, day: 28)) ?? Date()
        let approvedOct5 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 5))

        let dana = CoordinatorStudentInfo(
            id: "preview-dana",
            label: "Dana Yusuf",
            studentNumber: "ID0028",
            programme: "Bachelor of ICT",
            cohortID: "CLP cohort",
            contactEmail: "dana.yusuf@polytechnic.bh"
        )
        let ali = CoordinatorStudentInfo(
            id: "preview-ali",
            label: "Ali Hassan",
            studentNumber: "ID0019",
            programme: "Bachelor of ICT",
            cohortID: "CLP cohort",
            contactEmail: "ali.hassan@polytechnic.bh"
        )
        let omar = CoordinatorStudentInfo(
            id: "preview-omar",
            label: "Omar Khalid",
            studentNumber: "ID0014",
            programme: "Bachelor of ICT",
            cohortID: "CLP cohort",
            contactEmail: "omar.khalid@polytechnic.bh"
        )
        let layla = CoordinatorStudentInfo(
            id: "preview-layla",
            label: "Layla Salman",
            studentNumber: "ID0031",
            programme: "Bachelor of ICT",
            cohortID: "CLP cohort",
            contactEmail: "layla.salman@polytechnic.bh"
        )
        let yusuf = CoordinatorStudentInfo(
            id: "preview-yusuf",
            label: "Yusuf Adel",
            studentNumber: "ID0042",
            programme: "Bachelor of ICT",
            cohortID: "CLP cohort",
            contactEmail: "yusuf.adel@polytechnic.bh"
        )
        let sara = CoordinatorStudentInfo(
            id: "preview-sara",
            label: "Sara Majeed",
            studentNumber: "ID0053",
            programme: "Bachelor of ICT",
            cohortID: "CLP cohort",
            contactEmail: "sara.majeed@polytechnic.bh"
        )
        let hassan = CoordinatorStudentInfo(
            id: "preview-hassan",
            label: "Hassan Tariq",
            studentNumber: "ID0061",
            programme: "Bachelor of ICT",
            cohortID: "CLP cohort",
            contactEmail: "hassan.tariq@polytechnic.bh"
        )

        let approvedProposal = [
            ApprovedMilestoneSummary(
                id: "app-proposal",
                title: "Project proposal",
                stageName: "Launch",
                approvedAt: approvedOct5,
                dueAt: approvedOct5
            )
        ]

        let unassignedItem1 = CoordinatorUnassignedProjectItem(
            id: "proj-community-archive",
            projectID: "proj-community-archive",
            projectTitle: "Community archive",
            cohortID: "CLP cohort",
            projectStatusTitle: "Active",
            createdAt: createdDate,
            supportingDescription: "Grant project access to a supervisor",
            students: [dana],
            totalMilestonesCount: 7
        )

        let unassignedItem2 = CoordinatorUnassignedProjectItem(
            id: "proj-access-campus",
            projectID: "proj-access-campus",
            projectTitle: "Access campus",
            cohortID: "CLP cohort",
            projectStatusTitle: "Active",
            createdAt: createdDate,
            supportingDescription: "Student team is waiting for supervisor access",
            students: [ali],
            totalMilestonesCount: 7
        )

        let overdueSpecs: [(CoordinatorStudentInfo, String, Date, Int)] = [
            (omar, "Community portal", overdueOct16, 3),
            (layla, "Smart transit", overdueOct16, 2),
            (yusuf, "Solar telemetry", overdueOct18, 2),
            (sara, "Digital library", overdueOct18, 1),
            (hassan, "Lab scheduler", overdueOct18, 1)
        ]

        let overdueDetails: [CoordinatorOverdueCheckpointItem] = overdueSpecs.enumerated().map { index, entry in
            let (student, projectTitle, dueDate, approvedCount) = entry
            return CoordinatorOverdueCheckpointItem(
                id: "ms-overdue-\(index)",
                milestoneID: "ms-overdue-\(index)",
                projectID: "proj-overdue-\(index)",
                projectTitle: projectTitle,
                cohortID: "CLP cohort",
                student: student,
                supervisorSummary: "Dr House",
                statusBadgeText: "AT RISK",
                milestoneTitle: "Biweekly reflection 3",
                stageName: "Checkpoint",
                milestoneStatusTitle: "In progress",
                supportingDescription: "Follow up on the missing progress update · Due \(dueDate.formatted(.dateTime.day().month(.abbreviated)))",
                instructions: "Submit reflection and evidence for the checkpoint.",
                dueAt: dueDate,
                moodleURL: nil,
                latestSubmission: nil,
                approvedMilestones: approvedProposal,
                approvedMilestonesCount: approvedCount,
                applicableMilestonesCount: 7
            )
        }

        var cohortRecords: [CoordinatorCohortStudentRecord] = [
            CoordinatorCohortStudentRecord(
                id: dana.id,
                student: dana,
                statusKind: .noSupervisor,
                statusHeaderText: "ACCESS PENDING",
                statusTone: .attention,
                projectID: unassignedItem1.projectID,
                projectTitle: unassignedItem1.projectTitle,
                currentStage: .firstContact,
                currentMilestoneTitle: "Biweekly reflection 2",
                currentDueAt: nextCheckpoint,
                approvedMilestonesCount: 0,
                applicableMilestonesCount: 7,
                supervisorDisplay: "Unassigned",
                hasUnassignedProject: true,
                hasOverdueCheckpoint: false,
                unassignedProjectItem: unassignedItem1,
                progressDetailItem: nil
            ),
            CoordinatorCohortStudentRecord(
                id: omar.id,
                student: omar,
                statusKind: .checkpointOverdue,
                statusHeaderText: "CHECKPOINT OVERDUE",
                statusTone: .attention,
                projectID: overdueDetails[0].projectID,
                projectTitle: overdueDetails[0].projectTitle,
                currentStage: .checkpoint,
                currentMilestoneTitle: overdueDetails[0].milestoneTitle,
                currentDueAt: overdueDetails[0].dueAt,
                approvedMilestonesCount: 3,
                applicableMilestonesCount: 7,
                supervisorDisplay: "Dr House",
                hasUnassignedProject: false,
                hasOverdueCheckpoint: true,
                unassignedProjectItem: nil,
                progressDetailItem: overdueDetails[0]
            ),
            CoordinatorCohortStudentRecord(
                id: ali.id,
                student: ali,
                statusKind: .noSupervisor,
                statusHeaderText: "ACCESS PENDING",
                statusTone: .attention,
                projectID: unassignedItem2.projectID,
                projectTitle: unassignedItem2.projectTitle,
                currentStage: .firstContact,
                currentMilestoneTitle: "Biweekly reflection 2",
                currentDueAt: nextCheckpoint,
                approvedMilestonesCount: 1,
                applicableMilestonesCount: 7,
                supervisorDisplay: "Unassigned",
                hasUnassignedProject: true,
                hasOverdueCheckpoint: false,
                unassignedProjectItem: unassignedItem2,
                progressDetailItem: nil
            )
        ]

        for detail in overdueDetails.dropFirst() {
            cohortRecords.append(
                CoordinatorCohortStudentRecord(
                    id: detail.student.id,
                    student: detail.student,
                    statusKind: .checkpointOverdue,
                    statusHeaderText: "CHECKPOINT OVERDUE",
                    statusTone: .attention,
                    projectID: detail.projectID,
                    projectTitle: detail.projectTitle,
                    currentStage: .checkpoint,
                    currentMilestoneTitle: detail.milestoneTitle,
                    currentDueAt: detail.dueAt,
                    approvedMilestonesCount: detail.approvedMilestonesCount,
                    applicableMilestonesCount: detail.applicableMilestonesCount,
                    supervisorDisplay: detail.supervisorSummary,
                    hasUnassignedProject: false,
                    hasOverdueCheckpoint: true,
                    unassignedProjectItem: nil,
                    progressDetailItem: detail
                )
            )
        }

        // Add 77 on-track preview students so All (84), Needs action (7), Unassigned (2), Overdue (5) match Figma.
        for index in 1...77 {
            let number = String(format: "ID%04d", 100 + index)
            let name = index == 1 ? "Noor Ahmed" : (index == 2 ? "Maryam Isa" : "Cohort Student \(index)")
            let projectTitle = index == 1 ? "Campus Companion" : (index == 2 ? "Inclusive campus" : "Cohort Project \(index)")
            let student = CoordinatorStudentInfo(
                id: "preview-ontrack-\(index)",
                label: name,
                studentNumber: number,
                programme: "Bachelor of ICT",
                cohortID: "CLP cohort",
                contactEmail: "student\(index)@polytechnic.bh"
            )
            let detail = CoordinatorOverdueCheckpointItem(
                id: "ms-ontrack-\(index)",
                milestoneID: "ms-ontrack-\(index)",
                projectID: "proj-ontrack-\(index)",
                projectTitle: projectTitle,
                cohortID: "CLP cohort",
                student: student,
                supervisorSummary: "Dr Sara Al-Khalifa",
                statusBadgeText: "ON TRACK",
                milestoneTitle: "Biweekly reflection 3",
                stageName: "Checkpoint",
                milestoneStatusTitle: "In progress",
                supportingDescription: "Biweekly reflection 3 · Due 22 Oct · In progress",
                instructions: "Continue working toward the upcoming checkpoint.",
                dueAt: nextCheckpoint,
                moodleURL: nil,
                latestSubmission: nil,
                approvedMilestones: approvedProposal,
                approvedMilestonesCount: 3,
                applicableMilestonesCount: 7
            )
            cohortRecords.append(
                CoordinatorCohortStudentRecord(
                    id: student.id,
                    student: student,
                    statusKind: .onTrack,
                    statusHeaderText: "ON TRACK",
                    statusTone: .approved,
                    projectID: detail.projectID,
                    projectTitle: projectTitle,
                    currentStage: .checkpoint,
                    currentMilestoneTitle: "Biweekly reflection 3",
                    currentDueAt: nextCheckpoint,
                    approvedMilestonesCount: 3,
                    applicableMilestonesCount: 7,
                    supervisorDisplay: "Dr Sara Al-Khalifa",
                    hasUnassignedProject: false,
                    hasOverdueCheckpoint: false,
                    unassignedProjectItem: nil,
                    progressDetailItem: detail
                )
            )
        }

        let supervisors = [
            CoordinatorSupervisorCandidate(id: "sup-1", displayName: "Dr Sara", activeProjectCount: 3),
            CoordinatorSupervisorCandidate(id: "sup-2", displayName: "Dr House", activeProjectCount: 4)
        ]

        return CoordinatorOverviewSnapshot(
            retrievedAt: snapshotDate,
            cohortSubtitle: "CLP cohort · Monitoring and assignments",
            programmeTitle: "Bachelor of ICT",
            grantedCohortIDs: ["CLP cohort"],
            studentsCount: 84,
            projectsCount: 28,
            actionsCount: 7,
            onTrackCount: 77,
            nextCheckpointDate: nextCheckpoint,
            overdueCheckpointsCount: 5,
            unassignedStudentsCount: 2,
            unplacedStudentsCount: 0,
            unassignedProjectsCount: 2,
            needsActionStudentsCount: 7,
            overdueStudentsCount: 5,
            totalMilestonesCount: 196,
            actionItems: [.unassignedProject(unassignedItem1), .unassignedProject(unassignedItem2)]
                + overdueDetails.map(CoordinatorActionItem.overdueCheckpoint),
            cohortStudents: cohortRecords,
            observedSupervisors: supervisors,
            warnings: [],
            isLoadingDetails: false,
            previewCheckIns: [
                "Omar Khalid · 23 Oct, 10:00",
                "Dana Yusuf · 24 Oct, 14:00"
            ]
        )
    }

    static var previewEmptyQueue: CoordinatorOverviewSnapshot {
        let calendar = Calendar(identifier: .gregorian)
        let snapshotDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 19)) ?? Date()
        let nextCheckpoint = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22)) ?? Date()

        return CoordinatorOverviewSnapshot(
            retrievedAt: snapshotDate,
            cohortSubtitle: "CLP cohort · Monitoring and assignments",
            programmeTitle: "Bachelor of ICT",
            grantedCohortIDs: ["CLP cohort"],
            studentsCount: 84,
            projectsCount: 28,
            actionsCount: 0,
            onTrackCount: 84,
            nextCheckpointDate: nextCheckpoint,
            overdueCheckpointsCount: 0,
            unassignedStudentsCount: 0,
            unplacedStudentsCount: 0,
            unassignedProjectsCount: 0,
            needsActionStudentsCount: 0,
            overdueStudentsCount: 0,
            totalMilestonesCount: 196,
            actionItems: [],
            cohortStudents: Array(Self.previewPopulated.cohortStudents.filter { $0.statusKind == .onTrack }),
            observedSupervisors: [
                CoordinatorSupervisorCandidate(id: "sup-1", displayName: "Dr Sara", activeProjectCount: 4)
            ],
            warnings: [],
            isLoadingDetails: false,
            previewCheckIns: []
        )
    }
}
#endif
