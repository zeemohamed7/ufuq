import Foundation

/// Read-only projection of server records. Never persisted by the student client.
public struct HorizonAward: Identifiable, Sendable {
    public let kind: AchievementKind
    public let projectID: String
    public let date: Date?
    public var id: String { kind.rawValue }

    public static func earned(
        studentID: String, issued: [EarnedAchievement], journeys: [(Project, JourneyTimeline)]
    ) -> [Self] {
        var awards = issued.filter { $0.studentID == studentID }.map {
            Self(kind: $0.kind, projectID: $0.projectID, date: $0.awardedAt)
        }
        for (project, timeline) in journeys {
            guard project.status != .cancelled, project.studentIDs.contains(studentID),
                  timeline.milestones.allSatisfy({ $0.studentID == studentID && $0.projectID == project.id })
            else { continue }

            func add(_ kind: AchievementKind, _ date: Date?) {
                awards.append(Self(kind: kind, projectID: project.id, date: date))
            }
            let approved = timeline.milestones.filter { $0.status == .approved }
            let dates = approved.compactMap(\.approvedAt)
            if Set(project.studentIDs).count > 1 && !approved.isEmpty {
                add(.teamCollaborator, dates.min())
            }
            if let thesis = approved.first(where: { $0.stage == .finalOrbit }) {
                add(.researchContributor, thesis.approvedAt)
            }
            let finalApproval = dates.count == approved.count ? dates.max() : nil
            if timeline.isComplete {
                add(.milestoneMaster, finalApproval)
            }
            if project.status == .completed || timeline.isComplete {
                let completion = project.completedAt ?? (timeline.isComplete ? finalApproval : nil)
                add(.firstProjectCompleted, completion)
                if !project.industryPartnerIDs.isEmpty { add(.industryExperience, completion) }
            }
        }

        // Keep the first known instance of each award across projects and server records.
        var seen = Set<AchievementKind>()
        return awards.sorted {
            let lhs = $0.date ?? .distantFuture
            let rhs = $1.date ?? .distantFuture
            if lhs != rhs { return lhs < rhs }
            if $0.id != $1.id { return $0.id < $1.id }
            return $0.projectID < $1.projectID
        }.filter { seen.insert($0.kind).inserted }.reversed()
    }
}
