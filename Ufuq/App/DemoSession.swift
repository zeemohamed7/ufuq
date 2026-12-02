import SwiftUI
import UfuqModels

@Observable
final class DemoSession {
    var role: UserRole?
    var savedOpportunityIDs: Set<String> = []


    func signOut() {
        role = nil
        savedOpportunityIDs = []
    }
}

extension UserRole {
    var title: String {
        switch self {
        case .student: "Student"
        case .supervisor: "Academic supervisor"
        case .industryPartner: "Industry partner"
        case .coordinator: "Coordinator"
        }
    }
}
