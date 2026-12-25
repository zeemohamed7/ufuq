import SwiftUI
import FirebaseFirestore
import UfuqModels

struct CoordinatorStudentProfile: View {
    let studentID: String
    let cohortID: String
    @Environment(AuthenticatedSession.self) private var session
    @State private var profile: StudentProfile?
    @State private var preview: CVPreviewSource?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Student profile").font(.headline)
            if let profile {
                UfuqGlassCard {
                    if !profile.introduction.isEmpty {
                        DirectoryDetailRow("About", profile.introduction, symbol: "person")
                        Divider()
                    }
                    if !profile.skills.isEmpty {
                        DirectoryDetailRow("Skills", profile.skills.map(\.applicationTitle).joined(separator: ", "), symbol: "star")
                        Divider()
                    }
                    if !profile.interests.isEmpty {
                        DirectoryDetailRow("Interests", profile.interests.joined(separator: ", "), symbol: "heart")
                        Divider()
                    }
                    if let goal = profile.developmentGoal {
                        DirectoryDetailRow("Development goal", goal.applicationTitle, symbol: "target")
                        Divider()
                    }
                    profileLink("LinkedIn", profile.linkedInURL, .linkedIn)
                    Divider()
                    profileLink("GitHub", profile.githubURL, .github)
                    Divider()
                    if let cv = profile.cv, cv.uploadedBy == studentID, cv.downloadURL != nil {
                        CVAttachmentRow(fileName: cv.fileName) { preview = CVPreviewSource(document: cv) }
                    } else {
                        DirectoryDetailRow("CV", profile.cv == nil ? "Not added" : "Private file", symbol: "doc.text")
                    }
                }
            } else if failed {
                Button("Profile unavailable. Retry") { Task { await load() } }
            } else { UfuqLoadingView() }
        }
        .task(id: "\(session.account?.id ?? "")_\(studentID)_\(cohortID)") { await load() }
        .sheet(item: $preview) { source in
            if let uid = session.account?.id { CVPreviewSheet(source: source, uid: uid) }
        }
    }

    @ViewBuilder private func profileLink(_ label: String, _ raw: String?, _ kind: ProfileLinkKind) -> some View {
        if let clean = ProfileLink.normalized(raw ?? "", kind: kind), let url = URL(string: clean) {
            Link(destination: url) {
                Label(label, systemImage: "arrow.up.right.square").frame(minHeight: 44)
            }
        } else {
            DirectoryDetailRow(label, "Not added", symbol: "link")
        }
    }

    private func load() async {
        profile = nil
        failed = false
        guard session.role == .coordinator else { return }
        do {
            let record = try await Firestore.firestore().collection("studentProfiles").document(studentID)
                .getDocument(source: .server).data(as: StudentProfile.self)
            try Task.checkCancellation()
            guard record.id == studentID, record.cohortID == cohortID else { failed = true; return }
            profile = record
        } catch { if !Task.isCancelled { failed = true } }
    }
}

struct SupervisorWorkloadSection: View {
    let account: AcademicDirectoryAccount
    let cohorts: [Cohort]
    @Environment(AuthenticatedSession.self) private var session
    @State private var counts: (students: Int, queue: Int)?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Workload in your cohorts").font(.headline)
            if let counts {
                UfuqGlassCard {
                    DirectoryDetailRow("Assigned students", String(counts.students), symbol: "graduationcap")
                    Divider()
                    DirectoryDetailRow("Action queue", String(counts.queue), symbol: "checklist")
                }
                Text("The queue includes reviews, requested revisions and overdue checkpoints.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if failed {
                Button("Workload unavailable. Retry") { Task { await load() } }
            } else { UfuqLoadingView() }
        }
        .task(id: "\(account.id)-\(CoordinatorRefreshCenter.shared.revision)") { await load() }
    }

    private func load() async {
        counts = nil
        failed = false
        guard let uid = session.account?.id, session.role == .coordinator else { return }
        let service = FirebaseAcademicAccessService()
        let projects = FirebaseProjectService()
        var students = Set<String>()
        var milestones = [Milestone]()
        do {
            for cohort in cohorts.map(\.id) where account.entry.accountStatus == .active {
                guard try await service.activeMemberIDs(cohortID: cohort, role: .supervisor).contains(account.id) else { continue }
                let roster = try await Firestore.firestore().collection("studentEnrollments")
                    .whereField("cohortID", isEqualTo: cohort)
                    .whereField("academicSupervisorID", isEqualTo: account.id)
                    .whereField("status", isEqualTo: "active").getDocuments(source: .server)
                for doc in roster.documents {
                    guard let student = doc.get("studentID") as? String else { throw FirebaseProjectService.ReadError.invalidRecord }
                    students.insert(student)
                }
                for project in try await projects.projects(cohortID: cohort) where project.supervisorIDs.contains(account.id) {
                    milestones += try await projects.milestones(projectID: project.id, uid: uid, role: .coordinator)
                }
            }
            try Task.checkCancellation()
            counts = (students.count,
                      SupervisorDashboardService.actionableMilestones(milestones, at: Date()).count)
        } catch { if !Task.isCancelled { failed = true } }
    }
}
