import Foundation

/// Automatic publisher cleanup never treats unanswered seat reservations as accepted placements.
public enum ApplicationCleanup {
    public static func shouldReject(_ application: Application, capacity: Int?, acceptedCount: Int, now: Date) -> Bool {
        if application.status == .offered {
            return application.offer.map { $0.responseDeadline <= now } ?? false
        }
        guard [.submitted, .reviewing, .shortlisted].contains(application.status),
              let capacity, capacity > 0 else { return false }
        return acceptedCount >= capacity
    }
}
