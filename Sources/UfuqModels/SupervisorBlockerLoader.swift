import Foundation

public struct SupervisorBlocker: Sendable {
    public let project: Project
    public let report: ProjectBlocker
}

@MainActor
public enum SupervisorBlockerLoader {
    public static func load(
        projects: [Project],
        reports: (Project) async throws -> [ProjectBlocker]
    ) async throws -> [SupervisorBlocker] {
        var seen = Set<String>()
        var items: [SupervisorBlocker] = []
        for project in projects where seen.insert(project.id).inserted {
            try Task.checkCancellation()
            let projectReports = try await reports(project)
            items.append(contentsOf: projectReports.map { SupervisorBlocker(project: project, report: $0) })
        }
        try Task.checkCancellation()
        return items.sorted {
            if ProjectBlocker.prioritizes($0.report, over: $1.report) { return true }
            if ProjectBlocker.prioritizes($1.report, over: $0.report) { return false }
            return $0.project.id < $1.project.id
        }
    }
}
