import FirebaseAuth
import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class LiveApplications {
    private(set) var opportunities: [Opportunity] = []
    private(set) var applications: [Application] = []
    private(set) var profile: StudentProfile?
    private(set) var withdrawingIDs: Set<String> = []
    private(set) var submittingIDs: Set<String> = []
    private(set) var pendingCV: UfuqModels.DocumentReference?
    enum PlacementState { case checking, available, active, failed }
    private(set) var placementState: PlacementState = .checking

    var placementRestriction: String? {
        switch placementState {
        case .checking: "Checking placement status…"
        case .available: nil
        case .active: "You already have an active project. You can apply again when it ends."
        case .failed: "Couldn’t check your placement. Refresh to try again."
        }
    }

    private func checkPlacement() async {
        do {
            let projects = try await FirebaseProjectService().projects(uid: account.id, role: .student)
            placementState = projects.contains { $0.status == .active } ? .active : .available
        } catch {
            placementState = .failed
        }
    }

    private func requireAvailablePlacement() async throws {
        await checkPlacement()
        if let placementRestriction { throw failure(placementRestriction) }
    }

    var busy = false
    var error: String?
    let account: UserAccount

    init(account: UserAccount) { self.account = account }

    private enum Scope { case full, catalogue, home }

    func load() async { await loadRecords(.full) }

    func loadCatalogue() async { await loadRecords(.catalogue) }

    // Home needs only offer titles and the profile. It checks placement separately.
    func loadDashboardRecords() async { await loadRecords(.home) }

    private func loadRecords(_ scope: Scope) async {
        guard !busy, withdrawingIDs.isEmpty, submittingIDs.isEmpty else { return }
        busy = true
        error = nil
        defer { busy = false }
        if scope == .full { await checkPlacement() }
        do {
            let db = Firestore.firestore()
            var applicationQuery = db.collection("applications").whereField("studentID", isEqualTo: account.id)
            if scope == .home {
                opportunities = []
                applicationQuery = applicationQuery.whereField("status", isEqualTo: ApplicationStatus.offered.rawValue)
            } else {
                let listings = try await db.collection("opportunities")
                    .whereField("status", isEqualTo: "published").getDocuments(source: .server)
                opportunities = try listings.documents.map {
                    let value = try $0.data(as: Opportunity.self)
                    guard value.id == $0.documentID else { throw failure("An opportunity has an invalid ID.") }
                    return value
                }
            }
            let records = try await applicationQuery.getDocuments(source: .server)
            applications = try records.documents.map {
                let value = try $0.data(as: Application.self)
                guard value.id == $0.documentID, value.studentID == account.id else {
                    throw failure("An application has an invalid ID.")
                }
                return value
            }.sorted { $0.updatedAt > $1.updatedAt }
            let now = Date()
            let needed = scope == .home ? applications.filter { ApplicantFilter.openOffers.includes($0, at: now) } : applications
            for id in Set(needed.map(\.opportunityID)).subtracting(opportunities.map(\.id)) {
                do {
                    let document = try await db.collection("opportunities").document(id).getDocument(source: .server)
                    if document.exists {
                        let value = try document.data(as: Opportunity.self)
                        guard value.id == id else { throw failure("An opportunity has an invalid ID.") }
                        opportunities.append(value)
                    }
                } catch let error as NSError where error.domain == FirestoreErrorDomain &&
                    error.code == FirestoreErrorCode.permissionDenied.rawValue {
                    // Closed or removed listings may no longer be student-readable.
                    // Keep the application visible as an unavailable opportunity.
                    continue
                }
            }
            let document = try await db.collection("studentProfiles").document(account.id).getDocument(source: .server)
            profile = document.exists ? try document.data(as: StudentProfile.self) : nil
            if let profile, profile.id != account.id { throw failure("Your profile has an invalid ID.") }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func uploadCV(_ file: CVFile) async throws {
        guard profile != nil else { throw failure("Complete your student profile before uploading a CV.") }
        do {
            // Await Storage acknowledgement before retaining any reference for Firestore.
            pendingCV = try await FirebaseCVService().upload(file, uid: account.id)
        } catch {
            throw failure("CV upload failed; your profile was not changed. \(error.localizedDescription)")
        }
        try await savePendingCV()
    }

    func savePendingCV() async throws {
        guard let uploaded = pendingCV else { return }
        let metadata = try Firestore.Encoder().encode(uploaded)
        // Retain pending metadata on failure so Retry saves the same immutable upload.
        // Updating only these fields preserves unrelated profile edits.
        guard profile?.id == account.id else { throw failure("Reload your student profile before saving the CV.") }
        guard Auth.auth().currentUser?.uid == account.id else {
            throw failure("Sign in again before saving the uploaded CV to your profile.")
        }
        do {
            try await Firestore.firestore().collection("studentProfiles").document(account.id)
                .updateData(["cv": metadata, "updatedAt": FieldValue.serverTimestamp()])
        } catch {
            // Keep pendingCV for metadata-only retry; never advertise it as the saved profile CV.
            throw failure("Your PDF uploaded, but saving it to your profile failed. Retry saving the CV. \(error.localizedDescription)")
        }
        profile?.cv = uploaded
        pendingCV = nil
    }

    func application(for id: String) -> Application? {
        applications.first { $0.opportunityID == id }
    }

    func saveDraft(opportunity: Opportunity, original: Application?, motivation: String,
                   experience: String) async throws -> Application {
        try await requireAvailablePlacement()
        let id = original?.id ?? "\(account.id)_\(opportunity.id)"
        let now = Date()
        // Drafts store editable text only. Profile/CV snapshots and consent belong to trusted submission.
        let value = Application(id: id, opportunityID: opportunity.id, studentID: account.id,
            snapshot: nil, motivation: motivation.trimmingCharacters(in: .whitespacesAndNewlines),
            relevantExperience: experience, consentedAt: nil,
            status: .draft, submittedAt: nil,
            createdAt: original?.createdAt ?? now, updatedAt: now)
        let reference = Firestore.firestore().collection("applications").document(id)
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let document = try transaction.getDocument(reference)
                if document.exists {
                    let current = try document.data(as: Application.self)
                    guard let original, current.status == .draft,
                          current.updatedAt == original.updatedAt else {
                        throw NSError(domain: "Applications", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "This application changed. Reopen it before saving again."])
                    }
                } else if original != nil {
                    throw NSError(domain: "Applications", code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "This draft is no longer available."])
                }
                var fields = try Firestore.Encoder().encode(value)
                fields["updatedAt"] = FieldValue.serverTimestamp()
                if original == nil { fields["createdAt"] = FieldValue.serverTimestamp() }
                transaction.setData(fields, forDocument: reference)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        let document = try await reference.getDocument(source: .server)
        let saved = try document.data(as: Application.self)
        applications.removeAll { $0.id == saved.id }
        applications.insert(saved, at: 0)
        return saved
    }

    func submit(opportunity: Opportunity, original: Application?, motivation: String,
                experience: String, eligibility: Bool, consent: Bool) async throws -> Application {
        try await requireAvailablePlacement()
        if let message = ApplicationSubmissionValidation.message(
            motivation: motivation, experience: experience, consent: consent,
            eligibility: eligibility, hasCV: profile?.cv != nil,
            status: opportunity.status, deadline: opportunity.applicationDeadline) {
            throw failure(message)
        }
        guard !busy else { throw failure("Wait for the application refresh to finish, then try again.") }
        guard pendingCV == nil else { throw failure("Finish saving your selected CV before submitting.") }
        guard let reviewedProfile = profile, reviewedProfile.id == account.id,
              reviewedProfile.cv != nil else { throw failure("Complete your student profile and save a CV first.") }
        let id = "\(account.id)_\(opportunity.id)"
        guard original == nil || original?.id == id else {
            throw failure("This older draft needs migration before it can be submitted.")
        }
        guard !submittingIDs.contains(id) else { throw failure("Your application is already being submitted.") }
        submittingIDs.insert(id)
        defer { submittingIDs.remove(id) }
        let uid = account.id
        let displayName = account.displayName
        let trimmed = motivation.trimmingCharacters(in: .whitespacesAndNewlines)
        let db = Firestore.firestore()
        let reference = db.collection("applications").document(id)
        let listing = db.collection("opportunities").document(opportunity.id)
        let profileReference = db.collection("studentProfiles").document(uid)
        let userReference = db.collection("users").document(uid)
        let event = db.collection("applicationEvents").document(id + "_submitted")
        // Read every authoritative source before writing; retries recheck deadline,
        // profile version and status. Rules independently enforce the same transition.
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let currentDocument = try transaction.getDocument(reference)
                let current = currentDocument.exists ? try currentDocument.data(as: Application.self) : nil
                if let current {
                    guard current.id == id, current.studentID == uid else {
                        throw Self.submissionError("This application does not belong to your account.")
                    }
                    // An acknowledged retry must not duplicate an application or event.
                    if current.status == .submitted { return nil }
                    guard let original, current.status == .draft, current.updatedAt == original.updatedAt else {
                        throw Self.submissionError("This application changed. Reopen it before submitting.")
                    }
                } else if original != nil {
                    throw Self.submissionError("This draft is no longer available.")
                }
                let latestOpportunity = try transaction.getDocument(listing).data(as: Opportunity.self)
                let profileDocument = try transaction.getDocument(profileReference)
                let latestProfile = try profileDocument.data(as: StudentProfile.self)
                let latestAccount = try transaction.getDocument(userReference).data(as: UserAccount.self)
                guard latestAccount.id == uid, latestAccount.status == .active,
                      latestAccount.roles.contains(.student) else {
                    throw Self.submissionError("An active student account is required.")
                }
                let comparisonEncoder = JSONEncoder()
                comparisonEncoder.outputFormatting = .sortedKeys
                let cvUnchanged = try comparisonEncoder.encode(latestProfile.cv) == comparisonEncoder.encode(reviewedProfile.cv)
                guard latestProfile.id == uid, latestProfile.programme == reviewedProfile.programme,
                      latestProfile.skills == reviewedProfile.skills, cvUnchanged,
                      latestAccount.displayName == displayName else {
                    throw Self.submissionError("Your profile changed. Reopen the application to review your latest profile and CV.")
                }
                guard latestOpportunity.id == opportunity.id,
                      latestOpportunity.status == .published,
                      latestOpportunity.applicationDeadline.map({ $0 > Date() }) ?? true else {
                    throw Self.submissionError("This opportunity is no longer accepting applications.")
                }
                guard let cv = latestProfile.cv, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !latestProfile.programme.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw Self.submissionError("Complete your student profile and save a CV first.")
                }
                let now = Date()
                let value = Application(id: id, opportunityID: opportunity.id, studentID: uid,
                    snapshot: ApplicantSnapshot(displayName: displayName, programme: latestProfile.programme,
                        skills: latestProfile.skills, cv: cv),
                    motivation: trimmed, relevantExperience: experience, consentedAt: now,
                    status: .submitted, submittedAt: now, createdAt: current?.createdAt ?? now, updatedAt: now,
                    eligibilityConfirmed: true)
                var fields = try Firestore.Encoder().encode(value)
                // Rules require the exact saved CV map. A Timestamp → Date → Timestamp
                // round trip can lose nanoseconds and make an unchanged CV compare unequal.
                guard let savedCV = profileDocument.data()?["cv"] as? [String: Any],
                      var snapshot = fields["snapshot"] as? [String: Any] else {
                    throw Self.submissionError("Your saved CV metadata is unavailable. Reload your profile before submitting.")
                }
                snapshot["cv"] = savedCV
                fields["snapshot"] = snapshot
                for key in ["submittedAt", "consentedAt", "updatedAt"] { fields[key] = FieldValue.serverTimestamp() }
                if current == nil {
                    fields["createdAt"] = FieldValue.serverTimestamp()
                    transaction.setData(fields, forDocument: reference)
                } else {
                    // Keep the original Firestore timestamp and identity fields on draft submission.
                    for key in ["createdAt", "id", "opportunityID", "studentID"] { fields.removeValue(forKey: key) }
                    transaction.updateData(fields, forDocument: reference)
                }
                transaction.setData([
                    "id": event.documentID, "applicationID": id, "actorID": uid,
                    "status": "submitted", "studentVisibleMessage": "You submitted this application.",
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: event)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        // Only display success after acknowledgement and an authoritative status read.
        do {
            let saved = try await reference.getDocument(source: .server).data(as: Application.self)
            applications.removeAll { $0.id == saved.id }
            applications.insert(saved, at: 0)
            return saved
        } catch {
            throw failure("Your submission was acknowledged, but its status could not be refreshed. Retry or refresh My applications to confirm it.")
        }
    }

    func respond(to application: Application, accept: Bool) async throws -> Project? {
        guard application.studentID == account.id, Auth.auth().currentUser?.uid == account.id else {
            throw failure("Sign in as the applicant to respond.")
        }
        if accept, applications.contains(where: { $0.id != application.id && $0.status == .accepted }) {
            throw failure("You’ve already accepted a placement offer.")
        }
        if accept { try await requireAvailablePlacement() }
        let placement = accept ? try await PlacementProvisioning.prepare(for: application) : nil
        let uid = account.id
        let db = Firestore.firestore()
        let reference = db.collection("applications").document(application.id)
        let response: ApplicationStatus = accept ? .accepted : .declined
        let event = db.collection("applicationEvents").document(application.id + "_" + response.rawValue)
        let seats = db.collection("offerSeatCounts").document(application.opportunityID)
        let accounts = db.collection("users")
        let sentEvent = db.collection("applicationEvents").document(application.id + "_offered")
        func commit(notifyPublisher: Bool) async throws {
            _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
                do {
                    let current = try transaction.getDocument(reference).data(as: Application.self)
                    guard current.id == reference.documentID, current.studentID == uid,
                          current.opportunityID == application.opportunityID else {
                        throw Self.submissionError("This application could not be verified.")
                    }
                    if current.status == response { return nil }
                    guard current.status == .offered, current.offer?.isValid(at: Date()) == true else {
                        throw Self.submissionError("This offer is no longer open for a response.")
                    }
                    let sent = try transaction.getDocument(sentEvent).data(as: ApplicationEvent.self)
                    guard sent.id == sentEvent.documentID, sent.applicationID == current.id,
                          sent.status == .offered, !sent.actorID.isEmpty, sent.actorID != uid else {
                        throw Self.submissionError("The offer sender could not be verified.")
                    }
                    try placement?.write(to: transaction, db: reference.firestore, student: uid)
                    let notification = accounts.document(sent.actorID)
                        .collection("notifications").document(event.documentID)
                    transaction.updateData(["status": response.rawValue, "updatedAt": FieldValue.serverTimestamp()],
                                           forDocument: reference)
                    transaction.setData([
                        "id": event.documentID, "applicationID": current.id, "actorID": uid,
                        "status": response.rawValue, "createdAt": FieldValue.serverTimestamp(),
                        "studentVisibleMessage": accept ? "You accepted the placement offer." : "You declined the placement offer."
                    ], forDocument: event)
                    if notifyPublisher {
                        transaction.setData([
                            "id": event.documentID, "recipientID": sent.actorID,
                            "title": accept ? "Offer accepted" : "Offer declined",
                            "message": accept ? "A student accepted your placement offer." : "A student declined your placement offer.",
                            "destination": NotificationDestination.application.rawValue, "recordID": current.id,
                            "createdAt": FieldValue.serverTimestamp(), "readAt": NSNull()
                        ], forDocument: notification)
                    }
                    // New offers already hold a seat. Older offers reserve one at acceptance.
                    let hasReservation = current.offerSeatReserved == true
                    if (accept && !hasReservation) || (!accept && hasReservation) {
                        transaction.setData([
                            "applicationID": current.id, "count": FieldValue.increment(Int64(accept ? 1 : -1)),
                            "updatedAt": FieldValue.serverTimestamp()
                        ], forDocument: seats, merge: true)
                    }
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
        }
        do {
            try await commit(notifyPublisher: true)
        } catch let error as NSError where error.domain == FirestoreErrorDomain &&
            error.code == FirestoreErrorCode.permissionDenied.rawValue {
            // The deployed placement rules may not support partner response notifications.
            // A rejected transaction writes nothing, so retry with the supported payload.
            try await commit(notifyPublisher: false)
        }
        if accept {
            placementState = .active
            do {
                try await withdrawCompetingApplications(acceptedID: application.id)
            } catch {
                await load()
                throw failure("Your offer was accepted, but some other applications could not be withdrawn.")
            }
        }
        do {
            let saved = try await reference.getDocument(source: .server).data(as: Application.self)
            applications.removeAll { $0.id == saved.id }
            applications.insert(saved, at: 0)
            if let placement {
                placementState = .active
                return try await db.collection("projects").document(placement.project.id)
                    .getDocument(source: .server).data(as: Project.self)
            }
            return nil
        } catch {
            throw failure("Your response was saved. Refresh the application to see the updated status.")
        }
    }

    private func withdrawCompetingApplications(acceptedID: String) async throws {
        let db = Firestore.firestore()
        let uid = account.id
        let collection = db.collection("applications")
        let accepted = try await collection.document(acceptedID).getDocument(source: .server).data(as: Application.self)
        let openStatuses: [ApplicationStatus] = [.submitted, .reviewing, .shortlisted, .offered]
        let pending = try await collection.whereField("studentID", isEqualTo: uid).getDocuments(source: .server)
        for document in pending.documents where document.documentID != acceptedID {
            let candidate = try document.data(as: Application.self)
            guard openStatuses.contains(candidate.status), candidate.createdAt <= accepted.updatedAt else { continue }
            let ref = document.reference
            let event = db.collection("applicationEvents").document(ref.documentID + "_withdrawn")
            _ = try await db.runTransaction { @Sendable transaction, errorPointer in
                do {
                    let current = try transaction.getDocument(ref).data(as: Application.self)
                    guard openStatuses.contains(current.status), current.createdAt <= accepted.updatedAt else { return nil }
                    var update: [String: Any] = ["status": "withdrawn", "updatedAt": FieldValue.serverTimestamp()]
                    if current.status == .offered {
                        update["offerSeatReserved"] = false
                        if current.offerSeatReserved == true {
                            transaction.setData([
                                "applicationID": current.id, "count": FieldValue.increment(Int64(-1)),
                                "updatedAt": FieldValue.serverTimestamp()
                            ], forDocument: ref.firestore.collection("offerSeatCounts").document(current.opportunityID), merge: true)
                        }
                    }
                    transaction.updateData(update, forDocument: ref)
                    transaction.setData([
                        "id": event.documentID, "applicationID": current.id, "acceptedApplicationID": acceptedID,
                        "actorID": uid, "status": "withdrawn", "createdAt": FieldValue.serverTimestamp(),
                        "studentVisibleMessage": "This application was withdrawn because you accepted another placement offer."
                    ], forDocument: event)
                } catch {
                    errorPointer?.pointee = error as NSError
                }
                return nil
            }
            applications.removeAll { $0.id == ref.documentID }
            applications.append(try await ref.getDocument(source: .server).data(as: Application.self))
        }
    }

    nonisolated private static func submissionError(_ message: String) -> NSError {
        NSError(domain: "Applications", code: 5, userInfo: [NSLocalizedDescriptionKey: message])
    }

    func withdraw(applicationID: String) async throws {
        guard !busy else { throw failure("Wait for the application refresh to finish, then try again.") }
        guard !withdrawingIDs.contains(applicationID) else { return }
        withdrawingIDs.insert(applicationID)
        defer { withdrawingIDs.remove(applicationID) }

        let uid = account.id
        let reference = Firestore.firestore().collection("applications").document(applicationID)
        let event = Firestore.firestore().collection("applicationEvents").document(applicationID + "_withdrawn")
        // Transaction retries recheck the latest status, including concurrent offer acceptance.
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let document = try transaction.getDocument(reference)
                let current = try document.data(as: Application.self)
                guard current.id == applicationID, current.studentID == uid else {
                    throw NSError(domain: "Applications", code: 3,
                        userInfo: [NSLocalizedDescriptionKey: "This application does not belong to your account."])
                }
                // A repeated request must not create another withdrawal or history event.
                if current.status == .withdrawn { return nil }
                guard current.status.canWithdraw else {
                    throw NSError(domain: "Applications", code: 4,
                        userInfo: [NSLocalizedDescriptionKey: "This application's status changed. Refresh to see the available actions."])
                }
                transaction.updateData(["status": "withdrawn", "updatedAt": FieldValue.serverTimestamp()],
                                       forDocument: reference)
                transaction.setData([
                    "id": event.documentID, "applicationID": applicationID, "actorID": uid,
                    "status": "withdrawn", "studentVisibleMessage": "You withdrew this application.",
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: event)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        let document = try await reference.getDocument(source: .server)
        let saved = try document.data(as: Application.self)
        applications.removeAll { $0.id == saved.id }
        applications.append(saved)
        applications.sort { $0.updatedAt > $1.updatedAt }
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "Applications", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
