import SwiftUI

struct CohortsView: View {
    var body: some View {
        WorkspacePage(title: "Academic Information") {
            WorkspaceSection(title: "Student Management") {
                NavigationLink {
                    AcademicAccountOnboardingView(role: .student)
                } label: {
                    WorkspaceRow(title: "Bulk student onboarding",
                                 subtitle: "Add students to an authorized cohort",
                                 symbol: "person.2")
                }
                .buttonStyle(.plain)
            }

            WorkspaceSection(title: "Academic Supervisor Management") {
                NavigationLink {
                    AcademicAccountOnboardingView(role: .academicSupervisor)
                } label: {
                    WorkspaceRow(title: "Bulk supervisor onboarding",
                                 subtitle: "Add supervisors to an authorized cohort",
                                 symbol: "person.crop.circle.badge.plus")
                }
                .buttonStyle(.plain)
            }
        }
    }
}
