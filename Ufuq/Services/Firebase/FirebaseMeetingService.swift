import Foundation
import FirebaseFirestore
import UfuqModels

@MainActor
struct FirebaseMeetingService {
    struct Inbox {
        var projects: [Project] = []
        var requests: [MeetingRequest] = []
        var names: [String: String] = [:]

        func project(_ id: String) -> Project? { projects.first { $0.id == id } }

        func active(_ request: MeetingRequest) -> Bool {
            guard let project = project(request.projectID) else { return false }
            return project.status == .active && project.studentIDs.contains(request.studentID)
                && project.supervisorIDs.contains(request.supervisorID)
        }

        func upcoming(at now: Date) -> [MeetingRequest] {
            requests.filter { active($0) && $0.isUpcoming(at: now) }
        }
    }

    private func collection(_ id: String) -> CollectionReference {
        Firestore.firestore().collection("projects").document(id).collection("meetingRequests")
    }

    func load(uid: String, role: UserRole, projectID: String? = nil, resolveNames: Bool = true) async throws -> Inbox {
        guard role == .student || role == .supervisor else { throw FirebaseProjectService.ReadError.assignmentUnavailable }
        let directory = FirebaseProjectMessagingService()
        var inbox = Inbox()
        if let projectID {
            inbox.projects = [try await directory.project(id: projectID)]
        } else {
            inbox.projects = try await FirebaseProjectService().projects(uid: uid, role: role)
        }
        for project in inbox.projects {
            try Task.checkCancellation()
            let page = try await collection(project.id)
                .whereField(role == .student ? "studentID" : "supervisorID", isEqualTo: uid)
                .getDocuments(source: .server)
            for doc in page.documents {
                let item = try doc.data(as: MeetingRequest.self)
                guard item.id == doc.documentID, item.projectID == project.id else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                inbox.requests.append(item)
            }
            if resolveNames && role == .supervisor {
                for student in project.studentIDs where inbox.names[student] == nil {
                    try Task.checkCancellation()
                    inbox.names[student] = try? await directory.studentDisplayName(
                        projectID: project.id, studentID: student)
                }
            }
        }
        inbox.requests.sort { $0.startsAt < $1.startsAt }
        return inbox
    }

    func send(id: String, project: Project, uid: String, role: UserRole, participant: String,
              startsAt: Date, mode: MeetingRequest.Mode, agenda: String, teamsLink: String) async throws {
        let student = role == .student ? uid : participant
        let supervisor = role == .supervisor ? uid : participant
        guard role == .student || role == .supervisor, student != supervisor,
              project.status == .active, project.studentIDs.contains(student),
              project.supervisorIDs.contains(supervisor), startsAt > Date(),
              let text = MeetingRequest.validated(agenda) else { throw FirebaseProjectService.ReadError.invalidRecord }
        var fields: [String: Any] = [
            "id": id, "projectID": project.id, "studentID": student, "supervisorID": supervisor,
            "startsAt": Timestamp(date: startsAt), "mode": mode.rawValue, "agenda": text,
            "createdAt": FieldValue.serverTimestamp(), "status": role == .supervisor ? "accepted" : "pending"
        ]
        if role == .supervisor { fields["scheduledBySupervisor"] = true }
        if role == .supervisor && mode == .teams && !teamsLink.isEmpty {
            guard MeetingRequest.teamsURL(teamsLink) != nil else { throw FirebaseProjectService.ReadError.invalidRecord }
            fields["teamsLink"] = teamsLink
        }
        try await collection(project.id).document(id).setData(fields)
    }

    func change(_ item: MeetingRequest, to status: MeetingRequest.Status,
                reply: String, teamsLink: String, uid: String, role: UserRole) async throws {
        guard item.canChange(to: status, uid: uid, role: role, at: .now) else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        var fields: [String: Any] = ["status": status.rawValue, "updatedAt": FieldValue.serverTimestamp()]
        if role == .supervisor, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let text = MeetingRequest.validated(reply) else { throw FirebaseProjectService.ReadError.invalidRecord }
            fields["reply"] = text
        }
        if status == .accepted && item.mode == .teams && !teamsLink.isEmpty {
            guard MeetingRequest.teamsURL(teamsLink) != nil else { throw FirebaseProjectService.ReadError.invalidRecord }
            fields["teamsLink"] = teamsLink
        }
        try await collection(item.projectID).document(item.id).updateData(fields)
    }
}
