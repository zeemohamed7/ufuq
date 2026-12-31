import Foundation
import FirebaseFirestore
import UfuqModels

@MainActor
struct FirebaseMeetingService {
    struct Inbox {
        var projects: [Project] = []
        var requests: [MeetingRequest] = []
        var names: [String: String] = [:]
        var namesUnavailable = false
        var academicInvitees: [String: Set<String>] = [:]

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

    func dashboardCounts(uid: String, role: UserRole) async throws -> MeetingDashboardCounts {
        let projects = try await FirebaseProjectService().projects(uid: uid, role: role)
        return try await dashboardCounts(uid: uid, role: role, projects: projects)
    }

    func dashboardCounts(uid: String, role: UserRole, projects: [Project]) async throws -> MeetingDashboardCounts {
        let inbox = try await loadInbox(uid: uid, role: role, projects: projects, resolveNames: false)
        let team = try await FirebaseTeamMeetingService().load(projects: inbox.projects, uid: uid, coordinator: role == .coordinator)
        return dashboardCounts(uid: uid, role: role, inbox: inbox, team: team)
    }

    func dashboardCounts(uid: String, role: UserRole, inbox: Inbox, team: [ProjectMeeting]) -> MeetingDashboardCounts {
        let now = Date()
        let states = inbox.requests.map {
            $0.listState(uid: uid, role: role, active: inbox.active($0), at: now)
        } + team.map {
            $0.listState(uid: uid, active: inbox.project($0.projectID)?.status == .active, at: now)
        }
        return MeetingDashboardCounts(states: states)
    }

    private func collection(_ id: String) -> CollectionReference {
        Firestore.firestore().collection("projects").document(id).collection("meetingRequests")
    }

    func load(uid: String, role: UserRole, projectID: String? = nil, resolveNames: Bool = true) async throws -> Inbox {
        let projects = try await accessibleProjects(uid: uid, role: role, projectID: projectID)
        return try await loadInbox(uid: uid, role: role, projects: projects, resolveNames: resolveNames)
    }

    func accessibleProjects(uid: String, role: UserRole, projectID: String?) async throws -> [Project] {
        if let projectID {
            return [try await FirebaseProjectMessagingService().project(id: projectID)]
        }
        return try await FirebaseProjectService().projects(uid: uid, role: role)
    }

    func loadInbox(uid: String, role: UserRole, projects: [Project], resolveNames: Bool = false) async throws -> Inbox {
        var inbox = Inbox(projects: projects)
        if role == .coordinator {
            // Coordinators never query private student–supervisor requests or chat projections.
            let directory = FirebaseAcademicAccessService()
            for (cohortID, projects) in Dictionary(grouping: inbox.projects, by: \.cohortID) {
                try Task.checkCancellation()
                do {
                    let students = try await directory.activeAcademicAccounts(cohortIDs: [cohortID], role: .student)
                    let supervisors = try await directory.activeAcademicSupervisors(cohortID: cohortID)
                    let studentIDs = Set(students.map(\.id))
                    let supervisorIDs = Set(supervisors.map(\.id))
                    for project in projects {
                        inbox.academicInvitees[project.id] = studentIDs.intersection(project.studentIDs)
                            .union(supervisorIDs.intersection(project.supervisorIDs)).subtracting([uid])
                    }
                    for entry in students + supervisors {
                        inbox.names[entry.id] = entry.displayName
                    }
                } catch {
                    try Task.checkCancellation()
                    inbox.namesUnavailable = true
                }
            }
        } else if role != .industryPartner {
            try await concurrentReads(projects, read: { project -> [MeetingRequest] in
                let page = try await self.collection(project.id)
                    .whereField(role == .student ? "studentID" : "supervisorID", isEqualTo: uid)
                    .getDocuments(source: .server)
                return try page.documents.map { doc in
                    let item = try doc.data(as: MeetingRequest.self)
                    guard item.id == doc.documentID, item.projectID == project.id else {
                        throw FirebaseProjectService.ReadError.invalidRecord
                    }
                    return item
                }
            }, consume: { inbox.requests.append(contentsOf: $0) })
        }
        inbox.requests.sort { $0.startsAt < $1.startsAt }
        if resolveNames {
            try await resolveParticipantNames(inbox: &inbox, uid: uid, role: role, meetings: [])
        }
        return inbox
    }

    func resolveParticipantNames(inbox: inout Inbox, uid: String, role: UserRole,
                                 meetings: [ProjectMeeting]) async throws {
        // Only resolve historical participants who actually appear in the inbox.
        var needed: [String: Set<String>] = [:]
        for meeting in meetings {
            needed[meeting.projectID, default: []].formUnion(meeting.participantIDs)
        }
        for request in inbox.requests {
            needed[request.projectID, default: []].insert(request.studentID)
        }
        var students: [String: [String]] = [:]
        var partners: [String: [Project]] = [:]
        for project in inbox.projects {
            let visible = needed[project.id] ?? []
            let inviting = project.status == .active && role != .coordinator
            if role != .coordinator {
                for id in project.studentIDs where id != uid && (inviting || visible.contains(id)) {
                    students[id, default: []].append(project.id)
                }
            }
            for id in project.industryPartnerIDs where id != uid && (inviting || visible.contains(id)) {
                partners[id, default: []].append(project)
            }
        }

        let directory = FirebaseProjectMessagingService()
        var names = inbox.names
        var failed = false
        try await concurrentReads(Array(students), read: { entry -> (String, String?, Bool) in
            var readFailed = false
            for projectID in entry.value {
                do {
                    if let name = try await directory.studentDisplayName(projectID: projectID, studentID: entry.key) {
                        return (entry.key, name, false)
                    }
                } catch {
                    try Task.checkCancellation()
                    readFailed = true
                }
            }
            let identity = try await self.participantName(entry.key)
            return (entry.key, identity.name, identity.name == nil && (readFailed || identity.failed))
        }, consume: { result in
            names[result.0] = result.1
            failed = failed || result.2
        })

        for (id, projects) in partners {
            try Task.checkCancellation()
            let identity = try await participantName(id)
            if let name = identity.name {
                names[id] = name
                continue
            }
            // A shared organisation label cannot identify individual partners on a team.
            let saved = projects.compactMap { Self.label($0.industryPartnerOrganizationName, id: id) }
            if let name = saved.first {
                names[id] = name
                continue
            }
            var readFailed = identity.failed
            for project in projects {
                do {
                    if let opportunity = try await FirebasePlacementOnboardingService()
                        .opportunity(for: project, includeClosed: true),
                       opportunity.publisherID == id,
                       let name = Self.label(opportunity.organizationName, id: id) {
                        names[id] = name
                        break
                    }
                } catch {
                    try Task.checkCancellation()
                    readFailed = true
                }
            }
            if names[id] == nil && readFailed { failed = true }
        }
        inbox.names = names
        inbox.namesUnavailable = inbox.namesUnavailable || failed
    }

    private static func label(_ raw: String?, id: String) -> String? {
        guard let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, name != id, !name.contains("@") else { return nil }
        return name
    }

    private func participantName(_ id: String) async throws -> (name: String?, failed: Bool) {
        guard !id.isEmpty, !id.contains("/") else { return (nil, false) }
        do {
            let snapshot = try await Firestore.firestore().collection("participantNames")
                .document(id).getDocument(source: .server)
            return (Self.label(snapshot.get("displayName") as? String, id: id), false)
        } catch {
            try Task.checkCancellation()
            let failure = error as NSError
            // An optional projection may be restricted. Keep the role label in that case.
            let restricted = failure.domain == FirestoreErrorDomain &&
                failure.code == FirestoreErrorCode.permissionDenied.rawValue
            return (nil, !restricted)
        }
    }

    func send(id: String, project: Project, uid: String, role: UserRole, participant: String,
              startsAt: Date, mode: MeetingRequest.Mode, agenda: String, teamsLink: String) async throws {
        let student = role == .student ? uid : participant
        let supervisor = role == .supervisor ? uid : participant
        guard role == .student || role == .supervisor, student != supervisor,
              project.status == .active, project.studentIDs.contains(student),
              project.supervisorIDs.contains(supervisor), startsAt > Date(),
              let text = MeetingRequest.validated(agenda) else { throw FirebaseProjectService.ReadError.invalidRecord }
        let eventID = UUID().uuidString
        var fields: [String: Any] = [
            "id": id, "projectID": project.id, "studentID": student, "supervisorID": supervisor,
            "startsAt": Timestamp(date: startsAt), "mode": mode.rawValue, "agenda": text,
            "createdAt": FieldValue.serverTimestamp(), "status": role == .supervisor ? "accepted" : "pending",
            "notificationEventID": eventID
        ]
        if role == .supervisor { fields["scheduledBySupervisor"] = true }
        if role == .supervisor && mode == .teams && !teamsLink.isEmpty {
            guard MeetingRequest.teamsURL(teamsLink) != nil else { throw FirebaseProjectService.ReadError.invalidRecord }
            fields["teamsLink"] = teamsLink
        }
        let batch = Firestore.firestore().batch()
        batch.setData(fields, forDocument: collection(project.id).document(id))
        try MeetingNotifications.add(to: batch, eventID: eventID,
                                     event: role == .supervisor ? .scheduled : .invited,
                                     projectID: project.id, meetingID: id, kind: "legacy",
                                     recipients: [participant])
        try await batch.commit()
    }

    func change(_ item: MeetingRequest, to status: MeetingRequest.Status,
                reply: String, teamsLink: String, uid: String, role: UserRole) async throws {
        guard item.canChange(to: status, uid: uid, role: role, at: .now) else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let eventID = UUID().uuidString
        var fields: [String: Any] = ["status": status.rawValue, "updatedAt": FieldValue.serverTimestamp(),
                                     "notificationEventID": eventID]
        if role == .supervisor, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let text = MeetingRequest.validated(reply) else { throw FirebaseProjectService.ReadError.invalidRecord }
            fields["reply"] = text
        }
        if status == .accepted && item.mode == .teams && !teamsLink.isEmpty {
            guard MeetingRequest.teamsURL(teamsLink) != nil else { throw FirebaseProjectService.ReadError.invalidRecord }
            fields["teamsLink"] = teamsLink
        }
        let recipient = uid == item.studentID ? item.supervisorID : item.studentID
        let event: MeetingNotifications.Event = status == .cancelled ? .cancelled :
            status == .accepted ? .accepted : .declined
        let batch = Firestore.firestore().batch()
        batch.updateData(fields, forDocument: collection(item.projectID).document(item.id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: event, projectID: item.projectID,
                                     meetingID: item.id, kind: "legacy", recipients: [recipient])
        try await batch.commit()
        SystemNotificationService.shared.scheduleReminderRefresh()
    }

    func proposeReschedule(_ item: MeetingRequest, startsAt: Date, uid: String, role: UserRole) async throws {
        guard item.canProposeReschedule(uid: uid, role: role, at: .now),
              startsAt > .now, startsAt != item.startsAt else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let eventID = UUID().uuidString
        let invitee = uid == item.studentID ? item.supervisorID : item.studentID
        let batch = Firestore.firestore().batch()
        batch.updateData([
            "rescheduleStartsAt": Timestamp(date: startsAt),
            "rescheduleProposedBy": uid,
            "rescheduleResponses": [invitee: "pending"],
            "reschedulePendingCount": 1,
            "updatedAt": FieldValue.serverTimestamp(),
            "notificationEventID": eventID
        ], forDocument: collection(item.projectID).document(item.id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: .rescheduleProposed,
                                     projectID: item.projectID, meetingID: item.id, kind: "legacy",
                                     recipients: [invitee])
        try await batch.commit()
    }

    func respondToReschedule(_ item: MeetingRequest, uid: String,
                             response: MeetingRequest.RescheduleResponse) async throws {
        guard item.canRespondToReschedule(uid: uid, at: .now), response != .pending,
              let proposed = item.rescheduleStartsAt, let organizer = item.rescheduleProposedBy else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let eventID = UUID().uuidString
        var fields: [AnyHashable: Any] = [
            FieldPath(["rescheduleResponses", uid]): response.rawValue,
            "updatedAt": FieldValue.serverTimestamp(),
            "notificationEventID": eventID,
            "rescheduleStartsAt": FieldValue.delete(),
            "rescheduleProposedBy": FieldValue.delete(),
            "reschedulePendingCount": FieldValue.delete()
        ]
        let event: MeetingNotifications.Event
        if response == .accepted {
            fields["startsAt"] = Timestamp(date: proposed)
            event = .rescheduled
        } else {
            event = .rescheduleDeclined
        }
        let batch = Firestore.firestore().batch()
        batch.updateData(fields, forDocument: collection(item.projectID).document(item.id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: event, projectID: item.projectID,
                                     meetingID: item.id, kind: "legacy", recipients: [organizer])
        try await batch.commit()
    }
}
