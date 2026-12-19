import Foundation

/// Name-only, trusted projection; no student contact, profile or academic fields.
public struct StudentDisplay: Codable, Sendable {
    public let displayName: String
    public init(displayName: String) { self.displayName = displayName }
}

public struct SupervisorDataSnapshot: Sendable {
    public var projects: [Project]
    public var names: [String: String] = [:]
    public var milestones: [Milestone] = []
    public var submissions: [ProgressSubmission] = []
    public var loadingProjectIDs: Set<String>
    public var loadingSubmissionProjectIDs: Set<String>
    public var unavailableProjectIDs: Set<String> = []
    public var warnings: [String] = []
    public init(projects: [Project]) {
        self.projects = projects
        self.loadingProjectIDs = Set(projects.map(\.id))
        self.loadingSubmissionProjectIDs = Set(projects.map(\.id))
    }
}

/// Assignments are authoritative; ancillary read failures never remove them.
@MainActor
public enum SupervisorDataLoader {
    public static func missingNameWarning(projectTitle: String) -> String {
        "\(projectTitle): a student's display name is not available yet."
    }

    public static func load(
        projects: [Project],
        names: (Project) async throws -> [String: String],
        milestones: (Project) async throws -> [Milestone],
        submissions: (Project) async throws -> [ProgressSubmission],
        publish: (SupervisorDataSnapshot) -> Void
    ) async throws -> SupervisorDataSnapshot {
        var snapshot = SupervisorDataSnapshot(projects: projects)
        publish(snapshot)
        for project in projects {
            try Task.checkCancellation()
            do {
                let resolved = try await names(project)
                for studentID in Set(project.studentIDs) {
                    if let name = resolved[studentID]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                        snapshot.names["\(project.id)#\(studentID)"] = name
                    } else {
                        snapshot.warnings.append(missingNameWarning(projectTitle: project.title))
                    }
                }
            } catch {
                try Task.checkCancellation()
                snapshot.warnings.append("\(project.title): student names could not be loaded. Assignments are still shown.")
            }
            try Task.checkCancellation()
            publish(snapshot)
            do { snapshot.milestones += try await milestones(project) }
            catch {
                try Task.checkCancellation()
                snapshot.unavailableProjectIDs.insert(project.id)
                snapshot.warnings.append("\(project.title): milestone progress could not be loaded.")
            }
            snapshot.loadingProjectIDs.remove(project.id)
            try Task.checkCancellation()
            publish(snapshot)
            do { snapshot.submissions += try await submissions(project) }
            catch {
                try Task.checkCancellation()
                snapshot.warnings.append("\(project.title): submission details could not be loaded; milestone status is still shown.")
            }
            snapshot.loadingSubmissionProjectIDs.remove(project.id)
            try Task.checkCancellation()
            publish(snapshot)
        }
        return snapshot
    }
}
