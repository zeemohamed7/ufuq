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
                        SupervisorMascot()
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

private struct SupervisorMascot: View {
    private let suit = LinearGradient(colors: [.white, UfuqTheme.action],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        ZStack {
            ForEach([-1, 1], id: \.self) { side in
                Capsule().fill(suit).frame(width: 9, height: 13)
                    .rotationEffect(.degrees(Double(side) * -18))
                    .offset(x: CGFloat(side) * 7, y: 22)
            }
            Capsule().fill(suit).frame(width: 9, height: 18)
                .rotationEffect(.degrees(30)).offset(x: -14, y: 12)
            Capsule().fill(suit).frame(width: 20, height: 9)
                .rotationEffect(.degrees(-35)).offset(x: 16, y: 9)
            Image(systemName: "hand.raised.fill").font(.system(size: 13))
                .foregroundStyle(.white).rotationEffect(.degrees(20)).offset(x: 23, y: 1)
            RoundedRectangle(cornerRadius: 7).fill(suit).frame(width: 24, height: 20)
                .overlay {
                    HStack(spacing: 2) {
                        Circle().fill(UfuqTheme.gold).frame(width: 3, height: 3)
                        Capsule().fill(.white).frame(width: 5, height: 2)
                    }
                    .padding(2).background(UfuqTheme.onAction, in: RoundedRectangle(cornerRadius: 3))
                }
                .offset(y: 12)
            Capsule().fill(UfuqTheme.accent).frame(width: 24, height: 6).offset(y: 6)
            helmet.offset(y: -10)
            Image(systemName: "sparkle").font(.system(size: 11, weight: .bold))
                .foregroundStyle(UfuqTheme.gold).offset(x: 21, y: -23)
        }
        .rotationEffect(.degrees(-9))
        .frame(width: 58, height: 60)
        .accessibilityHidden(true)
    }

    private var helmet: some View {
        ZStack {
            Capsule().fill(UfuqTheme.action).frame(width: 46, height: 16)
            Ellipse().fill(suit).frame(width: 40, height: 36)
            Capsule().fill(LinearGradient(colors: [.indigo, UfuqTheme.onAction, .black],
                                           startPoint: .topLeading, endPoint: .bottom))
                .frame(width: 33, height: 24)
                .overlay {
                    HStack(spacing: 8) {
                        Capsule().frame(width: 3, height: 6)
                        Capsule().frame(width: 3, height: 6)
                    }
                    .foregroundStyle(.white)
                    Capsule().fill(.white.opacity(0.65)).frame(width: 8, height: 2)
                        .rotationEffect(.degrees(-28)).offset(x: -9, y: -7)
                }
                .offset(y: 1)
        }
    }
}
