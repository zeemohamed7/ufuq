import UfuqModels

extension UserRole {
    var title: String {
        switch self {
        case .student: "Student"
        case .supervisor: "Academic Supervisor"
        case .industryPartner: "Industry Partner"
        case .coordinator: "Coordinator"
        }
    }
}
