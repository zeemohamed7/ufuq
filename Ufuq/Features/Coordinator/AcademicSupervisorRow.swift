import SwiftUI
import FirebaseFirestore
import UfuqModels

struct AcademicSupervisorRow: View {
    let studentID: String
    let cohortID: String
    var coordinatorStudentName: String?
    @State private var supervisor: String?
    @State private var supervisorID: String?
    @State private var choices: [AcademicDirectoryEntry] = []
    @State private var pending = false
    @State private var failed = false
    @State private var saving = false

    var body: some View {
        Group {
            if coordinatorStudentName != nil {
                assignment
            } else {
                UfuqGlassCard {
                    HStack(spacing: 14) {
                        UfuqCrew(role: .guide)
                        assignment
                        if let supervisorID, supervisor != nil, !failed {
                            NavigationLink {
                                AcademicConversationView(chat: AcademicChat(
                                    studentID: studentID, supervisorID: supervisorID, cohort: cohortID))
                            } label: {
                                Image(systemName: "bubble.left.fill")
                                    .foregroundStyle(UfuqTheme.action)
                                    .frame(width: 44, height: 44)
                                    .background(UfuqTheme.action.opacity(0.14), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Message your supervisor")
                        }
                    }
                }
            }
        }
        .task(id: "\(studentID)_\(cohortID)") { await load() }
    }

    private var assignment: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(coordinatorStudentName == nil ? "Your supervisor" : "Supervisor")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            if failed {
                Button("Couldn’t load assignment. Retry") { Task { await load() } }
            } else if let supervisor {
                Text(supervisor).font(coordinatorStudentName == nil ? .headline : .subheadline.weight(.semibold))
            } else if pending {
                if choices.isEmpty {
                    Text("Assignment pending").font(.subheadline)
                } else {
                    Menu("Assign supervisor") {
                        ForEach(choices) { person in
                            Button(person.displayName) { Task { await assign(person) } }
                        }
                    }.disabled(saving)
                }
            } else { UfuqLoadingView() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load() async {
        failed = false
        pending = false
        supervisor = nil
        supervisorID = nil
        choices = []
        do {
            let enrollment = try await Firestore.firestore().collection("studentEnrollments")
                .document("\(studentID)_\(cohortID)").getDocument(source: .server)
            guard enrollment.get("status") as? String == "active" else { failed = true; return }
            supervisorID = enrollment.get("academicSupervisorID") as? String
            supervisor = enrollment.get("academicSupervisorName") as? String
            if supervisor == nil {
                if coordinatorStudentName != nil {
                    let service = FirebaseAcademicAccessService()
                    if try await service.cohort(cohortID: cohortID).isActive {
                        choices = try await service.activeAcademicSupervisors(cohortID: cohortID)
                            .filter { $0.id != studentID }
                    }
                }
                pending = true
            }
        } catch { failed = true }
    }

    private func assign(_ person: AcademicDirectoryEntry) async {
        guard let name = coordinatorStudentName, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await FirebaseAcademicAccessService().changeAdvisor(studentID: studentID, name: name,
                cohortID: cohortID, previous: nil, next: person.id, supervisorName: person.displayName)
            supervisor = person.displayName
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
        } catch { failed = true }
    }
}
