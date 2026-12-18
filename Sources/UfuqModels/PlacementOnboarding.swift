import Foundation

public enum PlacementOnboarding {
    public static func nextUnacknowledgedProject(
        from projects: [Project],
        studentID: String,
        acknowledgedProjectIDs: Set<String>
    ) -> Project? {
        projects
            .filter {
                $0.status == .active &&
                    $0.studentIDs.contains(studentID) &&
                    !acknowledgedProjectIDs.contains($0.id)
            }
            .sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
                return $0.id < $1.id
            }
            .first
    }
}
