import UfuqModels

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
