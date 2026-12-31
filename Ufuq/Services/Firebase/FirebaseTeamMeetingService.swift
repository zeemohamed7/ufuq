import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
struct FirebaseTeamMeetingService {
    private func collection(_ projectID: String) -> CollectionReference {
        Firestore.firestore().collection("projects").document(projectID).collection("teamMeetings")
    }

    func load(projects: [Project], uid: String, coordinator: Bool = false) async throws -> [ProjectMeeting] {
        var meetings: [ProjectMeeting] = []
        try await concurrentReads(projects, read: { project -> [ProjectMeeting] in
            try Task.checkCancellation()
            let meetingsRef = self.collection(project.id)
            let query = coordinator
                ? meetingsRef.whereField("organizerID", isEqualTo: uid).whereField("coordinatorOrganized", isEqualTo: true)
                : meetingsRef.whereField("participantIDs", arrayContains: uid)
            let snapshot = try await query.getDocuments(source: .server)
            return try snapshot.documents.map { document in
                let meeting = try document.data(as: ProjectMeeting.self)
                guard meeting.id == document.documentID, meeting.projectID == project.id,
                      meeting.participantIDs.contains(uid),
                      !coordinator || (meeting.organizerID == uid && meeting.coordinatorOrganized == true) else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                return meeting
            }
        }, consume: { meetings.append(contentsOf: $0) })
        return meetings.sorted { $0.startsAt < $1.startsAt }
    }

    func create(id: String, project: Project, organizerID: String, invitees: Set<String>,
                startsAt: Date, mode: MeetingRequest.Mode, agenda: String, teamsLink: String,
                coordinator: Bool = false) async throws {
        let assigned = Set(project.studentIDs + project.supervisorIDs + (coordinator ? [] : project.industryPartnerIDs))
        guard project.status == .active, coordinator || assigned.contains(organizerID), !invitees.isEmpty,
              !invitees.contains(organizerID), invitees.isSubset(of: assigned),
              startsAt > Date(), let text = MeetingRequest.validated(agenda),
              teamsLink.isEmpty || (mode == .teams && MeetingRequest.teamsURL(teamsLink) != nil) else {
            throw FirebaseProjectService.ReadError.invalidRecord
        }
        let participants = [organizerID] + invitees.sorted()
        let eventID = UUID().uuidString
        var fields: [String: Any] = [
            "id": id, "projectID": project.id, "organizerID": organizerID,
            "participantIDs": participants,
            "responses": Dictionary(uniqueKeysWithValues: invitees.map { ($0, "pending") }),
            "startsAt": Timestamp(date: startsAt), "mode": mode.rawValue, "agenda": text,
            "createdAt": FieldValue.serverTimestamp(), "cancelled": false, "notificationEventID": eventID
        ]
        if coordinator { fields["coordinatorOrganized"] = true }
        if !teamsLink.isEmpty { fields["teamsLink"] = teamsLink }
        let batch = Firestore.firestore().batch()
        batch.setData(fields, forDocument: collection(project.id).document(id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: .invited, projectID: project.id,
                                     meetingID: id, kind: "team", recipients: invitees)
        try await batch.commit()
    }

    func respond(_ meeting: ProjectMeeting, uid: String, response: ProjectMeeting.Response) async throws {
        guard meeting.canRespond(uid: uid, at: .now), response != .pending else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let eventID = UUID().uuidString
        let batch = Firestore.firestore().batch()
        batch.updateData([
            FieldPath(["responses", uid]): response.rawValue,
            FieldPath(["updatedAt"]): FieldValue.serverTimestamp(),
            FieldPath(["notificationEventID"]): eventID
        ], forDocument: collection(meeting.projectID).document(meeting.id))
        try MeetingNotifications.add(to: batch, eventID: eventID,
                                     event: response == .accepted ? .accepted : .declined,
                                     projectID: meeting.projectID, meetingID: meeting.id, kind: "team",
                                     recipients: [meeting.organizerID])
        try await batch.commit()
        SystemNotificationService.shared.scheduleReminderRefresh()
    }

    func cancel(_ meeting: ProjectMeeting, uid: String) async throws {
        guard meeting.canCancel(uid: uid, at: .now) else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let eventID = UUID().uuidString
        let batch = Firestore.firestore().batch()
        batch.updateData(["cancelled": true, "updatedAt": FieldValue.serverTimestamp(),
                          "notificationEventID": eventID],
                         forDocument: collection(meeting.projectID).document(meeting.id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: .cancelled,
                                     projectID: meeting.projectID, meetingID: meeting.id, kind: "team",
                                     recipients: Set(meeting.participantIDs).subtracting([uid]))
        try await batch.commit()
        SystemNotificationService.shared.scheduleReminderRefresh()
    }

    func addLink(_ meeting: ProjectMeeting, uid: String, link: String) async throws {
        guard meeting.mode == .teams, meeting.teamsLink == nil, meeting.canJoin(uid: uid),
              meeting.startsAt > Date(), MeetingRequest.teamsURL(link) != nil else {
            throw FirebaseProjectService.ReadError.invalidRecord
        }
        let eventID = UUID().uuidString
        let batch = Firestore.firestore().batch()
        batch.updateData(["teamsLink": link, "updatedAt": FieldValue.serverTimestamp(),
                          "notificationEventID": eventID],
                         forDocument: collection(meeting.projectID).document(meeting.id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: .linkAdded,
                                     projectID: meeting.projectID, meetingID: meeting.id, kind: "team",
                                     recipients: Set(meeting.participantIDs).subtracting([uid]))
        try await batch.commit()
    }

    func proposeReschedule(_ meeting: ProjectMeeting, project: Project, uid: String, startsAt: Date) async throws {
        guard project.id == meeting.projectID, meeting.canProposeReschedule(uid: uid, at: .now, studentIDs: project.studentIDs), startsAt > .now,
              startsAt != meeting.startsAt else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let invitees = Set(meeting.participantIDs).subtracting([uid])
        let eventID = UUID().uuidString
        let responses = Dictionary(uniqueKeysWithValues: invitees.map { ($0, "pending") })
        let batch = Firestore.firestore().batch()
        batch.updateData([
            "rescheduleStartsAt": Timestamp(date: startsAt),
            "rescheduleProposedBy": uid,
            "rescheduleResponses": responses,
            "reschedulePendingCount": invitees.count,
            "updatedAt": FieldValue.serverTimestamp(),
            "notificationEventID": eventID
        ], forDocument: collection(meeting.projectID).document(meeting.id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: .rescheduleProposed,
                                     projectID: meeting.projectID, meetingID: meeting.id, kind: "team",
                                     recipients: invitees)
        try await batch.commit()
    }

    func respondToReschedule(_ meeting: ProjectMeeting, uid: String,
                             response: MeetingRequest.RescheduleResponse) async throws {
        guard meeting.canRespondToReschedule(uid: uid, at: .now), response != .pending,
              let proposed = meeting.rescheduleStartsAt else {
            throw FirebaseProjectService.ReadError.assignmentUnavailable
        }
        let eventID = UUID().uuidString
        var fields: [AnyHashable: Any] = [
            FieldPath(["rescheduleResponses", uid]): response.rawValue,
            "updatedAt": FieldValue.serverTimestamp(),
            "notificationEventID": eventID
        ]
        let recipients: Set<String>
        let event: MeetingNotifications.Event
        if response == .declined {
            fields["rescheduleStartsAt"] = FieldValue.delete()
            fields["rescheduleProposedBy"] = FieldValue.delete()
            fields["reschedulePendingCount"] = FieldValue.delete()
            recipients = Set(meeting.participantIDs).subtracting([uid])
            event = .rescheduleDeclined
        } else if meeting.reschedulePendingCount == 1 {
            fields["startsAt"] = Timestamp(date: proposed)
            fields["rescheduleStartsAt"] = FieldValue.delete()
            fields["rescheduleProposedBy"] = FieldValue.delete()
            fields["reschedulePendingCount"] = FieldValue.delete()
            recipients = Set(meeting.participantIDs).subtracting([uid])
            event = .rescheduled
        } else {
            fields["reschedulePendingCount"] = (meeting.reschedulePendingCount ?? 1) - 1
            recipients = [meeting.rescheduleProposedBy ?? meeting.organizerID]
            event = .rescheduleAccepted
        }
        let batch = Firestore.firestore().batch()
        batch.updateData(fields, forDocument: collection(meeting.projectID).document(meeting.id))
        try MeetingNotifications.add(to: batch, eventID: eventID, event: event,
                                     projectID: meeting.projectID, meetingID: meeting.id,
                                     kind: "team", recipients: recipients)
        try await batch.commit()
    }
}
