import FirebaseFirestore
import Foundation
import UfuqModels

@MainActor
struct FirebaseHorizonService {
    func load(
        uid: String,
        preloadedProjects: [Project]? = nil,
        preloadedProfile: StudentProfile? = nil
    ) async throws -> HorizonProgressSnapshot {
        let data = try await loadDetailed(
            uid: uid,
            preloadedProjects: preloadedProjects,
            preloadedProfile: preloadedProfile
        )
        return data.snapshot
    }

    func loadDetailed(
        uid: String,
        preloadedProjects: [Project]? = nil,
        preloadedProfile: StudentProfile? = nil
    ) async throws -> (snapshot: HorizonProgressSnapshot, profile: StudentProfile?) {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        let db = Firestore.firestore()
        let projectService = FirebaseProjectService()

        let projects: [Project]
        if let preloadedProjects {
            projects = preloadedProjects
        } else {
            projects = try await projectService.projects(uid: uid, role: .student)
        }
        try Task.checkCancellation()

        let profile: StudentProfile?
        if let preloadedProfile {
            profile = preloadedProfile
        } else {
            let doc = try? await db.collection("studentProfiles").document(uid).getDocument(source: .server)
            profile = (doc?.exists == true) ? try? doc?.data(as: StudentProfile.self) : nil
        }
        try Task.checkCancellation()

        var timelinesByProjectID: [String: JourneyTimeline] = [:]
        var submissions: [ProgressSubmission] = []

        for project in projects {
            try Task.checkCancellation()
            let timeline = try await projectService.journey(project: project, uid: uid, role: .student)
            timelinesByProjectID[project.id] = timeline

            let subSnapshot = try await db.collection("progressSubmissions")
                .whereField("projectID", isEqualTo: project.id)
                .whereField("studentID", isEqualTo: uid)
                .getDocuments(source: .server)
            for document in subSnapshot.documents {
                // Skip drafts that may omit final submitted fields.
                guard let submittedAt = document.data()["submittedAt"], !(submittedAt is NSNull) else { continue }
                let submission = try document.data(as: ProgressSubmission.self)
                guard submission.id == document.documentID,
                      submission.projectID == project.id,
                      submission.studentID == uid,
                      submission.submittedAt != nil else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                submissions.append(submission)
            }
        }
        try Task.checkCancellation()

        let reviews = try await loadReviews(for: submissions, in: db)
        try Task.checkCancellation()

        let meetingInbox = (try? await FirebaseMeetingService().load(uid: uid, role: .student, resolveNames: false))
        let teamMeetings = (try? await FirebaseTeamMeetingService().load(projects: projects, uid: uid)) ?? []
        let achievements = await loadAchievements(uid: uid, in: db)
        try Task.checkCancellation()

        let snapshot = CompetencyProgressBuilder.build(
            studentID: uid,
            projects: projects,
            timelinesByProjectID: timelinesByProjectID,
            submissions: submissions,
            reviews: reviews,
            meetingRequests: meetingInbox?.requests ?? [],
            teamMeetings: teamMeetings,
            achievements: achievements,
            profile: profile
        )
        return (snapshot, profile)
    }

    private func loadReviews(for submissions: [ProgressSubmission], in db: Firestore) async throws -> [SubmissionReview] {
        guard !submissions.isEmpty else { return [] }
        let ids = Array(Set(submissions.map(\.id)))
        var collected: [SubmissionReview] = []
        for submissionID in ids {
            try Task.checkCancellation()
            let reviewSnap = try await db.collection("submissionReviews")
                .whereField("submissionID", isEqualTo: submissionID)
                .getDocuments(source: .server)
            for document in reviewSnap.documents {
                let review = try document.data(as: SubmissionReview.self)
                guard review.id == document.documentID, review.submissionID == submissionID else {
                    throw FirebaseProjectService.ReadError.invalidRecord
                }
                collected.append(review)
            }
        }
        return collected
    }

    private func loadAchievements(uid: String, in db: Firestore) async -> [EarnedAchievement] {
        guard let snapshot = try? await db.collection("users").document(uid)
            .collection("achievements").getDocuments(source: .server) else {
            return []
        }
        return snapshot.documents.compactMap { document in
            guard let record = try? document.data(as: EarnedAchievement.self),
                  record.id == document.documentID else { return nil }
            return record
        }
    }
}
