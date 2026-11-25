import UfuqModels

extension ApplicationStatus {
    var applicationTitle: String {
        switch self {
        case .draft: "Draft"
        case .submitted: "Submitted"
        case .reviewing: "Under review"
        case .offered: "Offer received"
        case .accepted: "Accepted"
        case .rejected: "Not selected"
        case .declined: "Offer declined"
        case .withdrawn: "Withdrawn"
        }
    }
}

extension SkillCluster {
    var applicationTitle: String {
        switch self {
        case .communication: "Communication"
        case .teamwork: "Teamwork"
        case .problemSolving: "Problem solving"
        case .planningAndOrganization: "Planning and organization"
        case .learning: "Learning"
        case .initiativeAndEnterprise: "Initiative and enterprise"
        case .selfManagement: "Self-management"
        case .technology: "Technology"
        }
    }
}
