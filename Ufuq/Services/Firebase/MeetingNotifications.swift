import FirebaseFirestore
import Foundation

enum MeetingNotifications {
    static let maximumInvitees = 10

    enum Event {
        case invited, scheduled, accepted, declined, cancelled, linkAdded
        case rescheduleProposed, rescheduleAccepted, rescheduleDeclined, rescheduled

        var title: String {
            switch self {
            case .invited: "Meeting invitation"
            case .scheduled: "Meeting scheduled"
            case .accepted: "Meeting accepted"
            case .declined: "Meeting declined"
            case .cancelled: "Meeting cancelled"
            case .linkAdded: "Teams link added"
            case .rescheduleProposed: "Meeting time proposed"
            case .rescheduleAccepted: "Meeting time accepted"
            case .rescheduleDeclined: "Meeting time declined"
            case .rescheduled: "Meeting rescheduled"
            }
        }

        var message: String {
            switch self {
            case .invited: "You have been invited to a project meeting."
            case .scheduled: "A project meeting has been scheduled for you."
            case .accepted: "A participant accepted your meeting invitation."
            case .declined: "A participant declined your meeting invitation."
            case .cancelled: "A project meeting has been cancelled."
            case .linkAdded: "A Teams link was added to a project meeting."
            case .rescheduleProposed: "A new time was proposed for a project meeting."
            case .rescheduleAccepted: "A participant accepted the proposed meeting time."
            case .rescheduleDeclined: "A participant declined the proposed time; the original time remains."
            case .rescheduled: "The new meeting time was confirmed."
            }
        }
    }

    enum ServiceError: LocalizedError {
        case tooManyRecipients

        var errorDescription: String? {
            "This meeting has more than 10 invitees, so this action cannot notify everyone and is unavailable."
        }
    }

    static func add(to batch: WriteBatch, eventID: String, event: Event, projectID: String,
                    meetingID: String, kind: String, recipients: Set<String>) throws {
        guard recipients.count <= maximumInvitees else { throw ServiceError.tooManyRecipients }
        let db = Firestore.firestore()
        for recipient in recipients {
            let reference = db.collection("users").document(recipient).collection("notifications").document(eventID)
            batch.setData([
                "id": eventID, "recipientID": recipient, "title": event.title, "message": event.message,
                "destination": "meeting", "recordID": projectID, "meetingID": meetingID,
                "meetingKind": kind, "createdAt": FieldValue.serverTimestamp(), "readAt": NSNull()
            ], forDocument: reference)
        }
    }
}
