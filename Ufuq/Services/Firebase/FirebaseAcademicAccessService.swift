import CryptoKit
import FirebaseAuth
import FirebaseFirestore
import Foundation
import UfuqModels

struct AcademicAccessCatalogue: Sendable {
    let programmes: [Programme]
    let cohorts: [Cohort]
}

@MainActor
final class FirebaseAcademicAccessService {
    enum ServiceError: LocalizedError {
        case invalidRole
        case invalidResponse
        case invalidInput(String)
        case notAuthorized
        case notRegistered
        case registryDisabled
        case roleNotPermitted(UserRole)
        case accountConflict
        case cohortConflict

        var errorDescription: String? {
            switch self {
            case .invalidRole:
                "Only students and academic supervisors can be onboarded here."
            case .invalidResponse:
                "Firebase returned an invalid academic record."
            case let .invalidInput(message):
                message
            case .notAuthorized:
                "Your coordinator access to this cohort or programme has changed."
            case .notRegistered:
                "No matching university account was found."
            case .registryDisabled:
                "This registry entry is disabled. Ask a developer to review the account."
            case let .roleNotPermitted(role):
                "The registry permits this account as a \(role == .student ? "student" : "academic supervisor"), not as requested."
            case .accountConflict:
                "This account has an existing or inconsistent Ufuq role and cannot be onboarded to this cohort."
            case .cohortConflict:
                "A cohort with this programme, name and academic year may already exist, or your coordinator access changed. Refresh and try again."
            }
        }
    }

    struct Result: Sendable {
        let email: String
        let status: String
        let errorCode: String?
        let message: String?

        static func failure(_ email: String, code: String, message: String) -> Self {
            Self(email: email, status: "failed", errorCode: code, message: message)
        }
    }

    func catalogue(includeInactiveCohorts: Bool = false) async throws -> AcademicAccessCatalogue {
        let uid = try authenticatedCoordinatorID()
        let db = Firestore.firestore()
        let accessSnapshot = try await db.collection("coordinatorAccess").document(uid)
            .getDocument(source: .server)
        guard accessSnapshot.exists, let accessData = accessSnapshot.data(),
              let cohortIDs = accessData["cohortIDs"] as? [String] else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let access = try accessSnapshot.data(as: CoordinatorAccess.self)
        var assignedProgrammeID = access.assignedProgrammeID
        if assignedProgrammeID == nil, let firstCohortID = cohortIDs.first {
            let first = try await db.collection("cohorts").document(firstCohortID).getDocument(source: .server)
            assignedProgrammeID = first.data()?["programmeID"] as? String
        }
        guard let programmeID = assignedProgrammeID, validDocumentID(programmeID) else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }

        var cohorts = [Cohort]()
        for cohortID in Set(cohortIDs).sorted() {
            let snapshot: DocumentSnapshot
            do {
                snapshot = try await db.collection("cohorts").document(cohortID).getDocument(source: .server)
            } catch {
                // Old grants can contain cohorts from another programme; rules reject them.
                let failure = error as NSError
                if failure.domain == FirestoreErrorDomain && failure.code == FirestoreErrorCode.permissionDenied.rawValue {
                    continue
                }
                throw error
            }
            guard snapshot.exists else { throw ServiceError.invalidResponse }
            let cohort = try snapshot.data(as: Cohort.self)
            guard cohort.id == cohortID else { throw ServiceError.invalidResponse }
            if cohort.programmeID == programmeID && (includeInactiveCohorts || cohort.isActive) {
                cohorts.append(cohort)
            }
        }

        let programmeSnapshot = try await db.collection("programmes").document(programmeID).getDocument(source: .server)
        guard programmeSnapshot.exists else { throw ServiceError.invalidResponse }
        let programme = try programmeSnapshot.data(as: Programme.self)
        guard programme.id == programmeID else { throw ServiceError.invalidResponse }
        let programmes = includeInactiveCohorts || programme.isActive ? [programme] : []

        if !includeInactiveCohorts {
            let activeProgrammeIDs = Set(programmes.map(\.id))
            cohorts = cohorts.filter { activeProgrammeIDs.contains($0.programmeID) }
        }
        return AcademicAccessCatalogue(programmes: programmes, cohorts: cohorts)
    }

    func cohort(cohortID: String) async throws -> Cohort {
        guard validDocumentID(cohortID) else {
            throw ServiceError.invalidInput("Choose an authorized cohort.")
        }
        _ = try authenticatedCoordinatorID()
        let snapshot = try await Firestore.firestore().collection("cohorts").document(cohortID)
            .getDocument(source: .server)
        guard snapshot.exists else { throw ServiceError.invalidResponse }
        let cohort = try snapshot.data(as: Cohort.self)
        guard cohort.id == cohortID, !cohort.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ServiceError.invalidResponse
        }
        return cohort
    }

    func academicDirectory(cohortID: String, role: UserRole) async throws -> [AcademicDirectoryEntry] {
        guard validDocumentID(cohortID), role == .student || role == .supervisor else {
            throw ServiceError.invalidInput("Choose an authorized cohort and academic role.")
        }
        _ = try authenticatedCoordinatorID()
        let snapshot = try await Firestore.firestore()
            .collection("academicDirectory").document(cohortID).collection("accounts")
            .whereField("role", isEqualTo: role.rawValue)
            .getDocuments(source: .server)
        return try snapshot.documents.map { document in
            let entry = try document.data(as: AcademicDirectoryEntry.self)
            guard entry.id == document.documentID, entry.cohortID == cohortID,
                  entry.role == role else {
                throw ServiceError.invalidResponse
            }
            return entry
        }.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    private func membership(uid: String, cohortID: String, role: UserRole) throws -> FirebaseFirestore.DocumentReference {
        guard validDocumentID(uid), validDocumentID(cohortID),
              role == .student || role == .supervisor else { throw ServiceError.invalidResponse }
        return Firestore.firestore().collection(role == .student ? "studentEnrollments" : "supervisorParticipations")
            .document("\(uid)_\(cohortID)")
    }

    func hasActiveMembership(uid: String, cohortID: String, role: UserRole) async throws -> Bool {
        _ = try authenticatedCoordinatorID()
        let record = try await membership(uid: uid, cohortID: cohortID, role: role).getDocument(source: .server)
        guard record.get(role == .student ? "studentID" : "supervisorID") as? String == uid,
              record.get("cohortID") as? String == cohortID,
              let status = record.get("status") as? String else { throw ServiceError.invalidResponse }
        return status == "active"
    }

    func setMembershipActive(_ active: Bool, uid: String, cohortID: String, role: UserRole) async throws -> Bool {
        let actor = try authenticatedCoordinatorID()
        try await membership(uid: uid, cohortID: cohortID, role: role).updateData([
            "status": active ? "active" : "inactive", "updatedBy": actor, "updatedAt": FieldValue.serverTimestamp()
        ])
        // The grant change has already committed. Report repair failures separately.
        do {
            _ = try await supervisionPlan(cohortID: cohortID)
            return true
        } catch { return false }
    }

    func activeAcademicSupervisors(cohortID: String) async throws -> [AcademicDirectoryEntry] {
        let entries = try await academicDirectory(cohortID: cohortID, role: .supervisor)
        let activeIDs = try await activeMemberIDs(cohortID: cohortID, role: .supervisor)
        return entries.filter { $0.accountStatus == .active && activeIDs.contains($0.id) }
    }

    func activeAcademicAccounts(cohortIDs: [String], role: UserRole) async throws -> [AcademicDirectoryEntry] {
        try await academicAccounts(cohortIDs: cohortIDs, role: role).filter(\.isActive).map(\.entry)
    }

    func academicAccounts(cohortIDs: [String], role: UserRole,
                          validateMemberships: Bool = false) async throws -> [AcademicDirectoryAccount] {
        var entries: [AcademicDirectoryEntry] = []
        var activeIDsByCohort: [String: Set<String>] = [:]
        for cohortID in Set(cohortIDs).sorted() {
            try Task.checkCancellation()
            entries.append(contentsOf: try await academicDirectory(cohortID: cohortID, role: role))
            activeIDsByCohort[cohortID] = try await activeMemberIDs(
                cohortID: cohortID, role: role, validateRecords: validateMemberships
            )
        }
        return AcademicDirectoryAccount.grouped(entries, activeIDsByCohort: activeIDsByCohort)
    }

    func activeMemberIDs(cohortID: String, role: UserRole, validateRecords: Bool = false) async throws -> Set<String> {
        guard validDocumentID(cohortID), role == .student || role == .supervisor else { throw ServiceError.invalidResponse }
        _ = try authenticatedCoordinatorID()
        let student = role == .student
        let participations = try await Firestore.firestore()
            .collection(student ? "studentEnrollments" : "supervisorParticipations")
            .whereField("cohortID", isEqualTo: cohortID)
            .getDocuments(source: .server)
        var activeIDs = Set<String>()
        for document in participations.documents {
            let data = document.data()
            guard let status = data["status"] as? String,
                  (status == "active" || status == "inactive"),
                  data["cohortID"] as? String == cohortID,
                  let id = data[student ? "studentID" : "supervisorID"] as? String,
                  (!validateRecords || validDocumentID(id)), document.documentID == "\(id)_\(cohortID)" else {
                if validateRecords { throw ServiceError.invalidResponse }
                continue
            }
            if status == "active" { activeIDs.insert(id) }
        }
        return activeIDs
    }

    func createCohort(programmeID: String, name: String, academicYear: String,
                      isActive: Bool = true,
                      requestID: String = UUID().uuidString) async throws -> String {
        let uid = try authenticatedCoordinatorID()
        let db = Firestore.firestore()
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanYear = academicYear.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validDocumentID(programmeID), validRequestID(requestID),
              !cleanName.isEmpty, cleanName.count <= 120,
              !cleanYear.isEmpty, cleanYear.count <= 32,
              !cleanName.contains(where: { $0 == "/" || $0 == "|" }),
              !cleanYear.contains(where: { $0 == "/" || $0 == "|" }) else {
            throw ServiceError.invalidInput("Programme, cohort name and academic year are required.")
        }

        let accessSnapshot = try await db.collection("coordinatorAccess").document(uid)
            .getDocument(source: .server)
        guard accessSnapshot.exists, let accessData = accessSnapshot.data(),
              let cohortIDs = accessData["cohortIDs"] as? [String] else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let grant = try accessSnapshot.data(as: CoordinatorAccess.self)
        var assignedProgrammeID = grant.assignedProgrammeID
        var scopeCohortID: String?
        if assignedProgrammeID == nil, let firstID = cohortIDs.first {
            let first = try await db.collection("cohorts").document(firstID).getDocument(source: .server)
            assignedProgrammeID = first.data()?["programmeID"] as? String
            scopeCohortID = firstID
        }
        guard assignedProgrammeID == programmeID else { throw ServiceError.notAuthorized }

        let cohortID = "cohort_" + digest("\(uid):\(requestID)")
        let cohortRef = db.collection("cohorts").document(cohortID)
        let creationRequestRef = db.collection("cohortCreationRequests").document(cohortID)
        let reservationID = cohortNameReservationID(
            programmeID: programmeID, academicYear: cleanYear, name: cleanName
        )
        let normalizedName = normalizedCohortName(cleanName)
        let reservationRef = db.collection("cohortNameReservations").document(reservationID)
        let actorRef = db.collection("users").document(uid)
        let accessRef = db.collection("coordinatorAccess").document(uid)
        let programmeRef = db.collection("programmes").document(programmeID)
        let authorizedScopeCohortID = scopeCohortID
        let sourceCohortRef = authorizedScopeCohortID.map { db.collection("cohorts").document($0) }

        do {
            _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let actorSnapshot = try transaction.getDocument(actorRef)
                let accessSnapshot = try transaction.getDocument(accessRef)
                let programmeSnapshot = try transaction.getDocument(programmeRef)
                let existingCohortSnapshot = try transaction.getDocument(cohortRef)
                let creationRequestSnapshot = try transaction.getDocument(creationRequestRef)
                let sourceSnapshot = try sourceCohortRef.map { try transaction.getDocument($0) }
                let actor = actorSnapshot.data() ?? [:]
                let access = accessSnapshot.data() ?? [:]
                let programme = programmeSnapshot.data() ?? [:]
                let currentAccessCohorts = access["cohortIDs"] as? [String] ?? []

                guard actorSnapshot.exists, actor["id"] as? String == uid,
                      actor["status"] as? String == "active",
                      (actor["roles"] as? [String])?.contains("coordinator") == true else {
                    throw Self.failure(.notAuthorized)
                }
                guard accessSnapshot.exists, programmeSnapshot.exists,
                      programme["id"] as? String == programmeID,
                      programme["isActive"] as? Bool == true else {
                    throw Self.failure(.notAuthorized)
                }
                let assignedProgramme = access["programmeID"] as? String ?? (access["programmeIDs"] as? [String])?.first
                if let assignedProgramme {
                    guard assignedProgramme == programmeID else { throw Self.failure(.notAuthorized) }
                } else {
                    guard let authorizedScopeCohortID, let source = sourceSnapshot?.data(),
                          currentAccessCohorts.first == authorizedScopeCohortID,
                          source["id"] as? String == authorizedScopeCohortID,
                          source["programmeID"] as? String == programmeID else {
                        throw Self.failure(.notAuthorized)
                    }
                }

                if existingCohortSnapshot.exists || creationRequestSnapshot.exists {
                    let current = existingCohortSnapshot.data() ?? [:]
                    let request = creationRequestSnapshot.data() ?? [:]
                    guard current["id"] as? String == cohortID,
                          current["createdBy"] as? String == uid,
                          current["programmeID"] as? String == programmeID,
                          current["name"] as? String == cleanName,
                          current["academicYear"] as? String == cleanYear,
                          current["isActive"] as? Bool == isActive,
                          currentAccessCohorts.contains(cohortID),
                          request["id"] as? String == cohortID,
                          request["requestID"] as? String == requestID,
                          request["actorID"] as? String == uid,
                          request["programmeID"] as? String == programmeID,
                          (request["scopeCohortID"] as? String) == authorizedScopeCohortID,
                          request["name"] as? String == cleanName,
                          request["academicYear"] as? String == cleanYear,
                          request["isActive"] as? Bool == isActive else {
                        throw Self.failure(.invalidInput("This request ID was already used for different cohort details."))
                    }
                    return nil
                }

                guard !currentAccessCohorts.contains(cohortID) else {
                    throw Self.failure(.invalidResponse)
                }

                let timestamp = FieldValue.serverTimestamp()
                let scopeValue: Any = authorizedScopeCohortID.map { $0 as Any } ?? NSNull()
                transaction.setData([
                    "id": cohortID,
                    "requestID": requestID,
                    "cohortID": cohortID,
                    "actorID": uid,
                    "programmeID": programmeID,
                    "scopeCohortID": scopeValue,
                    "name": cleanName,
                    "academicYear": cleanYear,
                    "isActive": isActive,
                    "createdAt": timestamp
                ], forDocument: creationRequestRef)
                transaction.setData([
                    "id": cohortID,
                    "programmeID": programmeID,
                    "name": cleanName,
                    "academicYear": cleanYear,
                    "isActive": isActive,
                    "createdBy": uid,
                    "updatedBy": uid,
                    "createdAt": timestamp,
                    "updatedAt": timestamp
                ], forDocument: cohortRef)
                transaction.setData([
                    "id": reservationID,
                    "cohortID": cohortID,
                    "programmeID": programmeID,
                    "academicYear": cleanYear,
                    "normalizedName": normalizedName
                ], forDocument: reservationRef)
                transaction.updateData([
                    "cohortIDs": currentAccessCohorts + [cohortID],
                    "updatedAt": timestamp
                ], forDocument: accessRef)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            }
        } catch let error as NSError where Self.isPermissionDenied(error) {
            throw ServiceError.cohortConflict
        }
        return cohortID
    }

    func updateCohort(_ cohort: Cohort, name: String, academicYear: String,
                      isActive: Bool, requestID: String = UUID().uuidString) async throws {
        let uid = try authenticatedCoordinatorID()
        let db = Firestore.firestore()
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanYear = academicYear.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validDocumentID(cohort.id), validRequestID(requestID),
              !cleanName.isEmpty, cleanName.count <= 120,
              !cleanYear.isEmpty, cleanYear.count <= 32,
              !cleanName.contains(where: { $0 == "/" || $0 == "|" }),
              !cleanYear.contains(where: { $0 == "/" || $0 == "|" }) else {
            throw ServiceError.invalidInput("A cohort, name and academic year are required.")
        }

        let actorRef = db.collection("users").document(uid)
        let accessRef = db.collection("coordinatorAccess").document(uid)
        let cohortRef = db.collection("cohorts").document(cohort.id)
        let oldReservationID = cohortNameReservationID(
            programmeID: cohort.programmeID, academicYear: cohort.academicYear, name: cohort.name
        )
        let newReservationID = cohortNameReservationID(
            programmeID: cohort.programmeID, academicYear: cleanYear, name: cleanName
        )
        let normalizedName = normalizedCohortName(cleanName)
        let oldReservationRef = db.collection("cohortNameReservations").document(oldReservationID)
        let newReservationRef = db.collection("cohortNameReservations").document(newReservationID)
        do {
            _ = try await db.runTransaction { @Sendable transaction, errorPointer in
                do {
                    let actorSnapshot = try transaction.getDocument(actorRef)
                    let accessSnapshot = try transaction.getDocument(accessRef)
                    let cohortSnapshot = try transaction.getDocument(cohortRef)
                    let oldReservationSnapshot = try transaction.getDocument(oldReservationRef)
                    let actor = actorSnapshot.data() ?? [:]
                    let access = accessSnapshot.data() ?? [:]
                    let current = cohortSnapshot.data() ?? [:]
                    let assignedCohorts = access["cohortIDs"] as? [String] ?? []
                    guard actorSnapshot.exists, actor["id"] as? String == uid,
                          actor["status"] as? String == "active",
                          (actor["roles"] as? [String])?.contains("coordinator") == true,
                          accessSnapshot.exists, assignedCohorts.contains(cohort.id) else {
                        throw Self.failure(.notAuthorized)
                    }
                    guard cohortSnapshot.exists, current["id"] as? String == cohort.id,
                          current["programmeID"] as? String == cohort.programmeID else {
                        throw Self.failure(.invalidResponse)
                    }
                    let oldReservation = oldReservationSnapshot.data() ?? [:]
                    guard oldReservationSnapshot.exists,
                          oldReservation["id"] as? String == oldReservationID,
                          oldReservation["cohortID"] as? String == cohort.id else {
                        throw Self.failure(.invalidResponse)
                    }
                    if current["name"] as? String == cleanName,
                       current["academicYear"] as? String == cleanYear,
                       current["isActive"] as? Bool == isActive {
                        return nil
                    }
                    transaction.updateData([
                        "name": cleanName,
                        "academicYear": cleanYear,
                        "isActive": isActive,
                        "updatedBy": uid,
                        "updatedAt": FieldValue.serverTimestamp()
                    ], forDocument: cohortRef)
                    if newReservationID != oldReservationID {
                        transaction.deleteDocument(oldReservationRef)
                        transaction.setData([
                            "id": newReservationID,
                            "cohortID": cohort.id,
                            "programmeID": cohort.programmeID,
                            "academicYear": cleanYear,
                            "normalizedName": normalizedName
                        ], forDocument: newReservationRef)
                    }
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
        } catch let error as NSError where Self.isPermissionDenied(error) {
            throw ServiceError.cohortConflict
        }
    }

    private struct Candidate {
        let account: UniversityAccountRegistryEntry
    }

    private func candidate(email: String, role: UserRole, cohortID: String) async throws -> Candidate {
        guard validDocumentID(cohortID), !email.contains("/") else { throw ServiceError.invalidResponse }
        let snapshot = try await Firestore.firestore().collection("universityAccounts")
            .document(email).getDocument(source: .server)
        guard snapshot.exists else { throw ServiceError.notRegistered }
        let account = try snapshot.data(as: UniversityAccountRegistryEntry.self)
        guard account.normalizedEmail == email, validDocumentID(account.id),
              !account.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              account.displayName.count <= 120 else {
            throw ServiceError.invalidResponse
        }
        guard account.isEnabled else { throw ServiceError.registryDisabled }
        guard account.permittedRole == role else {
            throw ServiceError.roleNotPermitted(account.permittedRole)
        }
        return Candidate(account: account)
    }

    func reviewEmails(_ emails: [String], role: UserRole, cohortID: String) async throws -> [String: String] {
        _ = try authenticatedCoordinatorID()
        var issues = [String: String]()
        for email in emails {
            try Task.checkCancellation()
            do { _ = try await candidate(email: email, role: role, cohortID: cohortID) }
            catch let error as ServiceError { issues[email] = error.localizedDescription }
            catch { issues[email] = "Could not verify this address. Try again." }
        }
        return issues
    }

    func grantAccess(role: UserRole, cohortID: String, emails: [String]) async throws -> [Result] {
        guard role == .student || role == .supervisor else { throw ServiceError.invalidRole }
        let coordinatorID = try authenticatedCoordinatorID()
        var seen = Set<String>()
        var results = [Result]()

        var plan = role == .student ? try await supervisionPlan(cohortID: cohortID) : nil
        for rawEmail in emails {
            guard let email = Self.normalizeEmail(rawEmail) else {
                results.append(.failure(rawEmail, code: "invalid_email", message: "Enter a valid email address."))
                continue
            }
            guard seen.insert(email).inserted else {
                results.append(.failure(email, code: "duplicate_email", message: "This email appears more than once."))
                continue
            }

            do {
                let match = try await candidate(email: email, role: role, cohortID: cohortID)
                var candidatePlan = plan
                let advisor = candidatePlan?.pool.assign(studentID: match.account.id)
                let status = try await grantAccessToOne(
                    advisorID: advisor, advisorName: advisor.flatMap { plan?.names[$0] },
                    coordinatorID: coordinatorID,
                    universityAccount: match.account,
                    role: role,
                    cohortID: cohortID
                )
                plan = candidatePlan
                var message = status == "already_active"
                    ? "Academic access is already active for this cohort."
                    : "Academic access was granted for this cohort."
                if role == .student && advisor == nil { message += " Academic supervisor pending." }
                results.append(Result(email: email, status: status, errorCode: nil, message: message))
            } catch let error as ServiceError {
                results.append(.failure(email, code: error.code, message: error.localizedDescription))
            } catch let error as NSError where role == .student && Self.isPermissionDenied(error) {
                results.append(.failure(email, code: "grant_denied",
                    message: "Access denied. Check your cohort permissions, the student’s programme and any existing enrolment."))
            } catch {
                results.append(.failure(
                    email,
                    code: "access_grant_failed",
                    message: "Academic access could not be granted. Refresh and retry; if the issue persists, contact your coordinator."
                ))
            }
        }
        if role == .supervisor && results.contains(where: { $0.errorCode == nil }) {
            do { _ = try await supervisionPlan(cohortID: cohortID) }
            catch {
                return results.map { result in
                    guard result.errorCode == nil else { return result }
                    return Result(email: result.email, status: result.status, errorCode: nil,
                                  message: "Access granted. Refresh Cohort to retry academic assignments.")
                }
            }
        }
        return results
    }

    private func grantAccessToOne(
        advisorID: String?, advisorName: String?,
        coordinatorID: String,
        universityAccount: UniversityAccountRegistryEntry,
        role: UserRole,
        cohortID: String
    ) async throws -> String {
        let db = Firestore.firestore()
        guard validDocumentID(cohortID), universityAccount.id != coordinatorID else {
            throw ServiceError.accountConflict
        }
        let uid = universityAccount.id
        let programmeRef = db.collection("programmes")
        let cohortRef = db.collection("cohorts").document(cohortID)
        let accessRef = db.collection("coordinatorAccess").document(coordinatorID)
        let actorRef = db.collection("users").document(coordinatorID)
        let registryRef = db.collection("universityAccounts").document(universityAccount.normalizedEmail)
        let accountRef = db.collection("users").document(uid)
        let accountManagementRef = db.collection("academicAccountManagement")
            .document(cohortID).collection("accounts").document(uid)
        let studentProfileRef = db.collection("studentProfiles").document(uid)
        let relationshipCollection = role == .student ? "studentEnrollments" : "supervisorParticipations"
        let relationshipID = "\(uid)_\(cohortID)"
        let relationshipRef = db.collection(relationshipCollection).document(relationshipID)
        let operationRef = db.collection("academicAccessGrantOperations")
            .document(cohortID).collection("accounts").document(uid)
        let directoryRef = db.collection("academicDirectory")
            .document(cohortID).collection("accounts").document(uid)
        let directorySyncRef = db.collection("academicDirectorySync").document(uid)

        let existingRelationship: [String: Any]?
        do {
            let snapshot = try await relationshipRef.getDocument(source: .server)
            existingRelationship = snapshot.exists ? snapshot.data() : nil
        } catch let error as NSError where Self.isPermissionDenied(error) {
            // Missing relationship reads are deliberately denied; the grant transaction creates it.
            existingRelationship = nil
        }
        if let existingRelationship {
            if existingRelationship["status"] as? String == "inactive" {
                throw ServiceError.invalidInput("Cohort access was revoked. Open the person's directory details to restore access.")
            }
            let expectedID = role == .student
                ? existingRelationship["studentID"] as? String
                : existingRelationship["supervisorID"] as? String
            guard existingRelationship["id"] as? String == relationshipID,
                  expectedID == uid,
                  existingRelationship["cohortID"] as? String == cohortID,
                  existingRelationship["status"] as? String == "active",
                  role != .student || (existingRelationship["programmeID"] as? String) != nil else {
                throw ServiceError.accountConflict
            }
        }

        // Only an absent user is readable here. A denied probe never authorizes a write.
        let needsUser: Bool
        do {
            let probe = try await accountRef.getDocument(source: .server)
            needsUser = !probe.exists
        } catch let error as NSError where Self.isPermissionDenied(error) {
            needsUser = false
        }

        let shouldCreateStudentProfile: Bool
        if role == .student {
            do {
                let profileSnapshot = try await studentProfileRef.getDocument(source: .server)
                shouldCreateStudentProfile = !profileSnapshot.exists
            } catch let error as NSError where Self.isPermissionDenied(error) {
                // The grant can set the cohort without reading private profile fields.
                shouldCreateStudentProfile = false
            }
        } else {
            shouldCreateStudentProfile = false
        }

        let shouldReadRelationship = existingRelationship != nil
        let transactionResult = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let actorSnapshot = try transaction.getDocument(actorRef)
                let accessSnapshot = try transaction.getDocument(accessRef)
                let registrySnapshot = try transaction.getDocument(registryRef)
                let cohortSnapshot = try transaction.getDocument(cohortRef)
                let accountSnapshot = try transaction.getDocument(accountManagementRef)
                let operationSnapshot = try transaction.getDocument(operationRef)
                let directorySnapshot = try transaction.getDocument(directoryRef)
                let relationshipSnapshot = shouldReadRelationship
                    ? try transaction.getDocument(relationshipRef) : nil

                let actor = actorSnapshot.data() ?? [:]
                let access = accessSnapshot.data() ?? [:]
                let registryData = registrySnapshot.data() ?? [:]
                let cohort = cohortSnapshot.data() ?? [:]
                let account: [String: Any]
                if let stored = accountSnapshot.data() {
                    account = stored
                } else {
                    account = [
                        "id": uid, "cohortID": cohortID, "email": universityAccount.normalizedEmail,
                        "displayName": universityAccount.displayName,
                        "isProvisioned": !needsUser, "accountStatus": needsUser ? "unprovisioned" : "active",
                        "role": role.rawValue
                    ]
                }
                let directory = directorySnapshot.data() ?? [:]
                guard account["id"] as? String == uid,
                      account["cohortID"] as? String == cohortID,
                      Self.normalizeEmail(account["email"] as? String ?? "") == universityAccount.normalizedEmail,
                      let isProvisioned = account["isProvisioned"] as? Bool,
                      let accountStatus = account["accountStatus"] as? String,
                      let displayName = account["displayName"] as? String,
                      !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      account["role"] as? String == role.rawValue,
                      isProvisioned == !needsUser else {
                    throw Self.failure(.accountConflict)
                }

                let assignedCohorts = access["cohortIDs"] as? [String] ?? []
                guard actorSnapshot.exists, actor["id"] as? String == coordinatorID,
                      actor["status"] as? String == "active",
                      (actor["roles"] as? [String])?.contains("coordinator") == true,
                      accessSnapshot.exists, assignedCohorts.contains(cohortID) else {
                    throw Self.failure(.notAuthorized)
                }
                guard cohortSnapshot.exists, cohort["id"] as? String == cohortID,
                      cohort["isActive"] as? Bool == true,
                      let programmeID = cohort["programmeID"] as? String else {
                    throw Self.failure(.notAuthorized)
                }
                let currentProgrammeSnapshot = try transaction.getDocument(
                    programmeRef.document(programmeID)
                )
                let programme = currentProgrammeSnapshot.data() ?? [:]
                guard currentProgrammeSnapshot.exists, programme["id"] as? String == programmeID,
                      programme["isActive"] as? Bool == true else {
                    throw Self.failure(.notAuthorized)
                }
                guard registrySnapshot.exists,
                registryData["id"] as? String == uid,
                registryData["normalizedEmail"] as? String == universityAccount.normalizedEmail,
                registryData["permittedRole"] as? String == role.rawValue,
                registryData["isEnabled"] as? Bool == true,
                registryData["displayName"] as? String == universityAccount.displayName else {
                    throw Self.failure(.notRegistered)
                }
                if isProvisioned {
                    guard accountStatus == "active" else { throw Self.failure(.accountConflict) }
                } else {
                    guard accountStatus == "unprovisioned" else {
                        throw Self.failure(.accountConflict)
                    }
                }
                if let relationshipSnapshot, relationshipSnapshot.exists {
                    let relationship = relationshipSnapshot.data() ?? [:]
                    let expectedRoleID = role == .student
                          ? relationship["studentID"] as? String
                          : relationship["supervisorID"] as? String
                    guard relationship["id"] as? String == relationshipID,
                            expectedRoleID == uid,
                            relationship["cohortID"] as? String == cohortID,
                            relationship["status"] as? String == "active",
                            role != .student || relationship["programmeID"] as? String == programmeID else {
                          throw Self.failure(.accountConflict)
                    }
                }
                if operationSnapshot.exists {
                    let operation = operationSnapshot.data() ?? [:]
                    guard operation["id"] as? String == relationshipID,
                          operation["targetUID"] as? String == uid,
                            operation["normalizedEmail"] as? String == universityAccount.normalizedEmail,
                          operation["role"] as? String == role.rawValue,
                          operation["cohortID"] as? String == cohortID,
                          operation["programmeID"] as? String == programmeID else {
                        throw Self.failure(.accountConflict)
                    }
                    return "already_active"
                }

                let now = FieldValue.serverTimestamp()
                let programmeName = programme["name"] as? String ?? ""
                if needsUser {
                    transaction.setData([
                        "id": uid,
                        "displayName": universityAccount.displayName,
                        "email": universityAccount.normalizedEmail,
                        "roles": [role.rawValue],
                        "status": "active",
                        "academicProvisioningOperationID": cohortID,
                        "createdAt": now,
                        "updatedAt": now
                    ], forDocument: accountRef)
                } else {
                    transaction.updateData([
                        "roles": FieldValue.arrayUnion([role.rawValue]),
                        "academicProvisioningOperationID": cohortID,
                        "updatedAt": now
                    ], forDocument: accountRef)
                }
                if !accountSnapshot.exists {
                    transaction.setData([
                        "id": uid, "cohortID": cohortID, "email": universityAccount.normalizedEmail,
                        "displayName": universityAccount.displayName,
                        "isProvisioned": true, "accountStatus": "active",
                        "role": role.rawValue, "updatedAt": now
                    ], forDocument: accountManagementRef)
                } else {
                    transaction.updateData([
                        "accountStatus": "active",
                        "isProvisioned": true,
                        "role": role.rawValue,
                        "updatedAt": now
                    ], forDocument: accountManagementRef)
                }

                if shouldCreateStudentProfile {
                    transaction.setData([
                        "id": uid,
                        "programme": programmeName,
                        "programmeID": programmeID,
                        "cohortID": cohortID,
                        "contactEmail": universityAccount.normalizedEmail,
                        "introduction": "",
                        "interests": [String](),
                        "skills": [String](),
                        "developmentGoal": NSNull(),
                        "cv": NSNull(),
                        "recommendationConsent": false,
                        "updatedAt": now
                    ], forDocument: studentProfileRef)
                } else if role == .student && relationshipSnapshot?.exists != true {
                    // Rules check the previous cohort and enrolment in this same atomic grant.
                    transaction.updateData(["cohortID": cohortID, "updatedAt": now], forDocument: studentProfileRef)
                }

                if relationshipSnapshot?.exists != true {
                    if role == .student {
                        var enrollment: [String: Any] = [
                            "id": relationshipID,
                            "studentID": uid,
                            "programmeID": programmeID,
                            "cohortID": cohortID,
                            "status": "active",
                            "createdBy": coordinatorID,
                            "updatedBy": coordinatorID,
                            "createdAt": now,
                            "updatedAt": now
                        ]
                        if let advisorID, let advisorName {
                            enrollment["academicSupervisorID"] = advisorID
                            enrollment["academicSupervisorName"] = advisorName
                            enrollment["academicStudentName"] = displayName
                        }
                        transaction.setData(enrollment, forDocument: relationshipRef)
                    } else {
                        transaction.setData([
                            "id": relationshipID,
                            "supervisorID": uid,
                            "cohortID": cohortID,
                            "status": "active",
                            "createdBy": coordinatorID,
                            "updatedBy": coordinatorID,
                            "createdAt": now,
                            "updatedAt": now
                        ], forDocument: relationshipRef)
                    }
                }

                let directoryData: [String: Any] = [
                    "id": uid,
                    "cohortID": cohortID,
                    "role": role.rawValue,
                    "email": universityAccount.normalizedEmail,
                    "displayName": displayName,
                    "accountStatus": "active",
                    "programmeID": programmeID,
                    "updatedAt": now
                ]
                if directorySnapshot.exists {
                    guard directory["id"] as? String == uid,
                          directory["cohortID"] as? String == cohortID else {
                        throw Self.failure(.accountConflict)
                    }
                    transaction.setData(directoryData, forDocument: directoryRef)
                } else {
                    transaction.setData(directoryData, forDocument: directoryRef)
                }
                transaction.setData([
                    "id": uid,
                    "cohortIDs": FieldValue.arrayUnion([cohortID]),
                    "lastCohortID": cohortID
                ], forDocument: directorySyncRef, merge: true)

                transaction.setData([
                    "id": relationshipID,
                    "targetUID": uid,
                    "normalizedEmail": universityAccount.normalizedEmail,
                    "role": role.rawValue,
                    "cohortID": cohortID,
                    "programmeID": programmeID,
                    "coordinatorID": coordinatorID,
                    "createdAt": now
                ], forDocument: operationRef)
                return "access_granted"
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        guard let status = transactionResult as? String else {
            throw ServiceError.invalidResponse
        }
        return status
    }

    private func authenticatedCoordinatorID() throws -> String {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        return uid
    }

    private nonisolated static func normalizeEmail(_ value: String) -> String? {
        let email = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil,
              email.count <= 254 else { return nil }
        return email
    }

    private func validDocumentID(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil
    }

    private func validRequestID(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil
    }

    private func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func normalizedCohortName(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func cohortNameReservationID(programmeID: String, academicYear: String, name: String) -> String {
        "\(programmeID)|\(academicYear.trimmingCharacters(in: .whitespacesAndNewlines))|\(normalizedCohortName(name))"
    }

    private nonisolated static func failure(_ error: ServiceError) -> NSError {
        NSError(domain: "AcademicAccess", code: 1,
                userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
    }

    private nonisolated static func isPermissionDenied(_ error: NSError) -> Bool {
        error.domain == FirestoreErrorDomain &&
            error.code == FirestoreErrorCode.permissionDenied.rawValue
    }
}

private extension FirebaseAcademicAccessService.ServiceError {
    var code: String {
        switch self {
        case .invalidRole: "invalid_role"
        case .invalidResponse: "invalid_registry"
        case .invalidInput(_): "invalid_input"
        case .notAuthorized: "not_authorized"
        case .notRegistered: "not_registered"
        case .registryDisabled: "registry_disabled"
        case .roleNotPermitted: "role_not_permitted"
        case .accountConflict: "account_conflict"
        case .cohortConflict: "cohort_conflict"
        }
    }
}

extension FirebaseAcademicAccessService {
    struct SupervisionPlan {
        var pool: AcademicSupervisorPool
        let names: [String: String]
        let enrolled: Set<String>
        let supervisors: [String: String]
    }

    /// Repair legacy and pending enrolments without changing any project permissions.
    func supervisionPlan(cohortID: String) async throws -> SupervisionPlan {
        let active = try await cohort(cohortID: cohortID).isActive
        let eligible = try await activeAcademicSupervisors(cohortID: cohortID)
        let names = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0.displayName) })
        let records = try await Firestore.firestore().collection("studentEnrollments")
            .whereField("cohortID", isEqualTo: cohortID).getDocuments(source: .server)
        var existing = [String: String]()
        var enrolled = Set<String>()
        for record in records.documents where record.get("status") as? String == "active" {
            guard let id = record.get("studentID") as? String, record.documentID == "\(id)_\(cohortID)" else {
                throw ServiceError.invalidResponse
            }
            enrolled.insert(id)
            existing[id] = record.get("academicSupervisorID") as? String
        }
        // Before cohort assignments existed, an unambiguous project grant was the only
        // record of a student's supervisor. Preserve it when migrating existing students.
        var initial = existing
        if active && enrolled.contains(where: { existing[$0] == nil }) {
            var candidates = [String: Set<String>]()
            for project in try await FirebaseProjectService().projects(cohortID: cohortID) where project.status == .active {
                for id in project.studentIDs where enrolled.contains(id) && existing[id] == nil {
                    candidates[id, default: []].formUnion(project.supervisorIDs.filter { names[$0] != nil })
                }
            }
            for (id, ids) in candidates where ids.count == 1 { initial[id] = ids.first }
        }
        var pool = AcademicSupervisorPool(eligible: Set(names.keys), existing: initial)
        var supervisors = [String: String]()
        for student in try await academicDirectory(cohortID: cohortID, role: .student)
            .filter({ enrolled.contains($0.id) && $0.accountStatus == .active }).sorted(by: { $0.id < $1.id }) {
            let next = active ? pool.assign(studentID: student.id) : existing[student.id]
            if next != existing[student.id] {
                try await changeAdvisor(studentID: student.id, name: student.displayName, cohortID: cohortID,
                                        previous: existing[student.id], next: next, supervisorName: next.flatMap { names[$0] })
            }
            supervisors[student.id] = next.flatMap { names[$0] }
        }
        return SupervisionPlan(pool: pool, names: names, enrolled: enrolled, supervisors: supervisors)
    }

    func changeAdvisor(studentID: String, name: String, cohortID: String, previous: String?,
                       next: String?, supervisorName: String?) async throws {
        let actor = try authenticatedCoordinatorID()
        let ref = try membership(uid: studentID, cohortID: cohortID, role: .student)
        _ = try await Firestore.firestore().runTransaction { @Sendable transaction, errorPointer in
            do {
                let record = try transaction.getDocument(ref)
                guard record.get("status") as? String == "active",
                      record.get("academicSupervisorID") as? String == previous else {
                    throw Self.failure(.accountConflict)
                }
                var patch: [String: Any] = ["updatedBy": actor, "updatedAt": FieldValue.serverTimestamp()]
                if let next, let supervisorName {
                    patch["academicSupervisorID"] = next
                    patch["academicSupervisorName"] = supervisorName
                    patch["academicStudentName"] = name
                } else {
                    for key in ["academicSupervisorID", "academicSupervisorName", "academicStudentName"] {
                        patch[key] = FieldValue.delete()
                    }
                }
                transaction.updateData(patch, forDocument: ref)
            } catch { errorPointer?.pointee = error as NSError }
            return nil
        }
    }
}

extension FirebaseAcademicAccessService {
    struct RosterStudent: Sendable {
        let name: String
        var cohortIDs: Set<String>
    }

    func supervisedStudents(uid: String) async throws -> [String: RosterStudent] {
        let db = Firestore.firestore()
        let memberships = try await db.collection("supervisorParticipations")
            .whereField("supervisorID", isEqualTo: uid).getDocuments(source: .server)
        var roster = [String: RosterStudent]()
        for member in memberships.documents where member.get("status") as? String == "active" {
            guard let cohortID = member.get("cohortID") as? String else { throw ServiceError.invalidResponse }
            let enrollments = try await db.collection("studentEnrollments")
                .whereField("cohortID", isEqualTo: cohortID)
                .whereField("status", isEqualTo: "active")
                .whereField("academicSupervisorID", isEqualTo: uid)
                .getDocuments(source: .server)
            for doc in enrollments.documents {
                guard let id = doc.get("studentID") as? String, let name = doc.get("academicStudentName") as? String
                else { throw ServiceError.invalidResponse }
                roster[id, default: RosterStudent(name: name, cohortIDs: [])].cohortIDs.insert(cohortID)
            }
        }
        return roster
    }
}

extension FirebaseAcademicAccessService {
    func supervisorsForStudents(_ ids: Set<String>, cohortID: String) async throws -> Set<String> {
        let records = try await Firestore.firestore().collection("studentEnrollments")
            .whereField("cohortID", isEqualTo: cohortID).getDocuments(source: .server)
        return Set(records.documents.compactMap { record -> String? in
            guard record.get("status") as? String == "active",
                  let id = record.get("studentID") as? String, ids.contains(id) else { return nil }
            return record.get("academicSupervisorID") as? String
        })
    }
}
