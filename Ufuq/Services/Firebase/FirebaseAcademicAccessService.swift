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
        case duplicateRegistryEntry
        case registryDisabled
        case roleNotPermitted(UserRole)
        case accountConflict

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
                "This email is not in the academic account registry. Ask a developer to register the verified Auth account."
            case .duplicateRegistryEntry:
                "More than one academic registry entry matches this email. Ask a developer to resolve the duplicate."
            case .registryDisabled:
                "This registry entry is disabled. Ask a developer to review the account."
            case let .roleNotPermitted(role):
                "The registry permits this account as a \(role == .student ? "student" : "academic supervisor"), not as requested."
            case .accountConflict:
                "This account has inactive or incompatible Ufuq records. Ask a developer to review it."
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

    func catalogue() async throws -> AcademicAccessCatalogue {
        let uid = try authenticatedCoordinatorID()
        let db = Firestore.firestore()
        let accessSnapshot = try await db.collection("coordinatorAccess").document(uid)
            .getDocument(source: .server)
        guard accessSnapshot.exists, let accessData = accessSnapshot.data(),
              let cohortIDs = accessData["cohortIDs"] as? [String] else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let programmeIDs: [String]?
        if accessData["programmeIDs"] == nil {
            programmeIDs = nil
        } else if let ids = accessData["programmeIDs"] as? [String] {
            programmeIDs = ids
        } else {
            throw ServiceError.invalidResponse
        }
        let access = CoordinatorAccess(id: uid, cohortIDs: cohortIDs, programmeIDs: programmeIDs)

        var cohorts = [Cohort]()
        for cohortID in Set(access.cohortIDs).sorted() {
            let snapshot = try await db.collection("cohorts").document(cohortID)
                .getDocument(source: .server)
            guard snapshot.exists else { throw ServiceError.invalidResponse }
            let cohort = try snapshot.data(as: Cohort.self)
            guard cohort.id == cohortID else { throw ServiceError.invalidResponse }
            if cohort.isActive { cohorts.append(cohort) }
        }

        let requestedProgrammeIDs = Set((access.programmeIDs ?? []) + cohorts.map(\.programmeID)).sorted()
        var programmes = [Programme]()
        for programmeID in requestedProgrammeIDs {
            let snapshot = try await db.collection("programmes").document(programmeID)
                .getDocument(source: .server)
            guard snapshot.exists else { throw ServiceError.invalidResponse }
            let programme = try snapshot.data(as: Programme.self)
            guard programme.id == programmeID else { throw ServiceError.invalidResponse }
            if programme.isActive { programmes.append(programme) }
        }

        let activeProgrammeIDs = Set(programmes.map(\.id))
        cohorts = cohorts.filter { activeProgrammeIDs.contains($0.programmeID) }
        return AcademicAccessCatalogue(programmes: programmes, cohorts: cohorts)
    }

    func createCohort(programmeID: String, name: String, academicYear: String,
                      requestID: String = UUID().uuidString) async throws -> String {
        let uid = try authenticatedCoordinatorID()
        let db = Firestore.firestore()
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanYear = academicYear.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validDocumentID(programmeID), validRequestID(requestID),
              !cleanName.isEmpty, cleanName.count <= 120,
              !cleanYear.isEmpty, cleanYear.count <= 32 else {
            throw ServiceError.invalidInput("Programme, cohort name and academic year are required.")
        }

        let accessSnapshot = try await db.collection("coordinatorAccess").document(uid)
            .getDocument(source: .server)
        guard accessSnapshot.exists, let accessData = accessSnapshot.data(),
              let cohortIDs = accessData["cohortIDs"] as? [String] else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let programmeIDs = accessData["programmeIDs"] as? [String] ?? []
        var scopeCohortID: String?
        if !programmeIDs.contains(programmeID) {
            for cohortID in cohortIDs {
                let snapshot = try await db.collection("cohorts").document(cohortID)
                    .getDocument(source: .server)
                if snapshot.data()?["programmeID"] as? String == programmeID {
                    scopeCohortID = cohortID
                    break
                }
            }
            guard scopeCohortID != nil else { throw ServiceError.notAuthorized }
        }

        let cohortID = "cohort_" + digest("\(uid):\(requestID)")
        let cohortRef = db.collection("cohorts").document(cohortID)
        let creationRequestRef = db.collection("cohortCreationRequests").document(cohortID)
        let actorRef = db.collection("users").document(uid)
        let accessRef = db.collection("coordinatorAccess").document(uid)
        let programmeRef = db.collection("programmes").document(programmeID)
        let authorizedScopeCohortID = scopeCohortID
        let sourceCohortRef = authorizedScopeCohortID.map { db.collection("cohorts").document($0) }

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
                if !((access["programmeIDs"] as? [String] ?? []).contains(programmeID)) {
                    guard let authorizedScopeCohortID, let source = sourceSnapshot?.data(),
                          currentAccessCohorts.contains(authorizedScopeCohortID),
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
                          currentAccessCohorts.contains(cohortID),
                          request["id"] as? String == cohortID,
                          request["requestID"] as? String == requestID,
                          request["actorID"] as? String == uid,
                          request["programmeID"] as? String == programmeID,
                          (request["scopeCohortID"] as? String) == authorizedScopeCohortID,
                          request["name"] as? String == cleanName,
                          request["academicYear"] as? String == cleanYear else {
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
                    "createdAt": timestamp
                ], forDocument: creationRequestRef)
                transaction.setData([
                    "id": cohortID,
                    "programmeID": programmeID,
                    "name": cleanName,
                    "academicYear": cleanYear,
                    "isActive": true,
                    "createdBy": uid,
                    "updatedBy": uid,
                    "createdAt": timestamp,
                    "updatedAt": timestamp
                ], forDocument: cohortRef)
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
              !cleanYear.isEmpty, cleanYear.count <= 32 else {
            throw ServiceError.invalidInput("A cohort, name and academic year are required.")
        }

        let actorRef = db.collection("users").document(uid)
        let accessRef = db.collection("coordinatorAccess").document(uid)
        let cohortRef = db.collection("cohorts").document(cohort.id)
        _ = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let actorSnapshot = try transaction.getDocument(actorRef)
                let accessSnapshot = try transaction.getDocument(accessRef)
                let cohortSnapshot = try transaction.getDocument(cohortRef)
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
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    func grantAccess(role: UserRole, cohortID: String, emails: [String]) async throws -> [Result] {
        guard role == .student || role == .supervisor else { throw ServiceError.invalidRole }
        let coordinatorID = try authenticatedCoordinatorID()
        let db = Firestore.firestore()
        var seen = Set<String>()
        var results = [Result]()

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
                let matches = try await db.collection("academicAccountRegistry")
                    .whereField("normalizedEmail", isEqualTo: email)
                    .limit(to: 2)
                    .getDocuments(source: .server)
                guard !matches.documents.isEmpty else { throw ServiceError.notRegistered }
                guard matches.documents.count == 1 else { throw ServiceError.duplicateRegistryEntry }
                let registrySnapshot = matches.documents[0]
                let registry = try registrySnapshot.data(as: AcademicAccountRegistryEntry.self)
                guard registry.id == registrySnapshot.documentID,
                      registry.normalizedEmail == email else {
                    throw ServiceError.invalidResponse
                }
                guard registry.isEnabled else { throw ServiceError.registryDisabled }
                guard registry.permittedRole == role else { throw ServiceError.roleNotPermitted(registry.permittedRole) }

                let status = try await grantAccessToOne(
                    coordinatorID: coordinatorID,
                    registry: registry,
                    role: role,
                    cohortID: cohortID
                )
                let message = status == "already_active"
                    ? "Academic access is already active for this cohort."
                    : "Academic access was granted for this cohort."
                results.append(Result(email: email, status: status, errorCode: nil, message: message))
            } catch let error as ServiceError {
                results.append(.failure(email, code: error.code, message: error.localizedDescription))
            } catch {
                results.append(.failure(
                    email,
                    code: "access_grant_failed",
                    message: "Academic access could not be granted. Refresh and retry; if the issue persists, contact your coordinator."
                ))
            }
        }
        return results
    }

    private func grantAccessToOne(
        coordinatorID: String,
        registry: AcademicAccountRegistryEntry,
        role: UserRole,
        cohortID: String
    ) async throws -> String {
        let db = Firestore.firestore()
        guard validDocumentID(cohortID), registry.id != coordinatorID else {
            throw ServiceError.accountConflict
        }
        let uid = registry.id
        let programmeRef = db.collection("programmes")
        let cohortRef = db.collection("cohorts").document(cohortID)
        let accessRef = db.collection("coordinatorAccess").document(coordinatorID)
        let actorRef = db.collection("users").document(coordinatorID)
        let registryRef = db.collection("academicAccountRegistry").document(uid)
        let accountRef = db.collection("users").document(uid)
        let studentProfileRef = db.collection("studentProfiles").document(uid)
        let relationshipCollection = role == .student ? "studentEnrollments" : "supervisorParticipations"
        let relationshipID = "\(uid)_\(cohortID)"
        let relationshipRef = db.collection(relationshipCollection).document(relationshipID)
        let operationRef = db.collection("academicAccessGrantOperations").document(relationshipID)

        let transactionResult = try await db.runTransaction { @Sendable transaction, errorPointer in
            do {
                let actorSnapshot = try transaction.getDocument(actorRef)
                let accessSnapshot = try transaction.getDocument(accessRef)
                let registrySnapshot = try transaction.getDocument(registryRef)
                let cohortSnapshot = try transaction.getDocument(cohortRef)
                let accountSnapshot = try transaction.getDocument(accountRef)
                let profileSnapshot = try transaction.getDocument(studentProfileRef)
                let relationshipSnapshot = try transaction.getDocument(relationshipRef)
                let operationSnapshot = try transaction.getDocument(operationRef)

                let actor = actorSnapshot.data() ?? [:]
                let access = accessSnapshot.data() ?? [:]
                let registryData = registrySnapshot.data() ?? [:]
                let cohort = cohortSnapshot.data() ?? [:]
                let roles = accountSnapshot.data()?["roles"] as? [String] ?? []
                let account = accountSnapshot.data() ?? [:]
                let relationship = relationshipSnapshot.data() ?? [:]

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
                      registryData["normalizedEmail"] as? String == registry.normalizedEmail,
                      registryData["permittedRole"] as? String == role.rawValue,
                      registryData["isEnabled"] as? Bool == true else {
                    throw Self.failure(.notRegistered)
                }
                if accountSnapshot.exists {
                    guard account["id"] as? String == uid,
                          Self.normalizeEmail(account["email"] as? String ?? "") == registry.normalizedEmail,
                          account["status"] as? String == "active",
                          account["roles"] is [String],
                          Set(roles).count == roles.count,
                          !roles.contains(UserRole.industryPartner.rawValue),
                          !roles.contains(role == .student ? UserRole.supervisor.rawValue : UserRole.student.rawValue) else {
                        throw Self.failure(.accountConflict)
                    }
                }

                let programmeName = programme["name"] as? String ?? ""
                if role == .student, profileSnapshot.exists {
                    let profile = profileSnapshot.data() ?? [:]
                    let profileProgrammeID = profile["programmeID"] as? String
                    guard profile["id"] as? String == uid,
                          profile["cohortID"] as? String == cohortID,
                          (profileProgrammeID == programmeID ||
                           (profileProgrammeID == nil && profile["programme"] as? String == programmeName)) else {
                        throw Self.failure(.accountConflict)
                    }
                }
                if relationshipSnapshot.exists {
                    let expectedRoleID = role == .student ? relationship["studentID"] as? String : relationship["supervisorID"] as? String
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
                          operation["normalizedEmail"] as? String == registry.normalizedEmail,
                          operation["role"] as? String == role.rawValue,
                          operation["cohortID"] as? String == cohortID,
                          operation["programmeID"] as? String == programmeID else {
                        throw Self.failure(.accountConflict)
                    }
                    return "already_active"
                }

                var changed = false
                let now = FieldValue.serverTimestamp()
                var updatedRoles = roles
                if !accountSnapshot.exists {
                    transaction.setData([
                        "id": uid,
                        "email": registry.normalizedEmail,
                        "roles": [role.rawValue],
                        "status": "active",
                        "academicProvisioningOperationID": relationshipID,
                        "createdAt": now,
                        "updatedAt": now
                    ], forDocument: accountRef)
                    changed = true
                } else if !updatedRoles.contains(role.rawValue) {
                    updatedRoles.append(role.rawValue)
                    transaction.updateData([
                        "roles": updatedRoles,
                        "academicProvisioningOperationID": relationshipID,
                        "updatedAt": now
                    ], forDocument: accountRef)
                    changed = true
                }

                if role == .student {
                    if !profileSnapshot.exists {
                        transaction.setData([
                            "id": uid,
                            "programme": programmeName,
                            "programmeID": programmeID,
                            "cohortID": cohortID,
                            "contactEmail": registry.normalizedEmail,
                            "introduction": "",
                            "interests": [String](),
                            "skills": [String](),
                            "developmentGoal": NSNull(),
                            "cv": NSNull(),
                            "recommendationConsent": false,
                            "updatedAt": now
                        ], forDocument: studentProfileRef)
                        changed = true
                    } else {
                        let profile = profileSnapshot.data() ?? [:]
                        if profile["programmeID"] == nil ||
                            profile["programme"] as? String != programmeName {
                            transaction.updateData([
                                "programme": programmeName,
                                "programmeID": programmeID,
                                "updatedAt": now
                            ], forDocument: studentProfileRef)
                        }
                        changed = true
                    }
                }

                if !relationshipSnapshot.exists {
                    if role == .student {
                        transaction.setData([
                            "id": relationshipID,
                            "studentID": uid,
                            "programmeID": programmeID,
                            "cohortID": cohortID,
                            "status": "active",
                            "createdBy": coordinatorID,
                            "updatedBy": coordinatorID,
                            "createdAt": now,
                            "updatedAt": now
                        ], forDocument: relationshipRef)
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
                    changed = true
                }

                transaction.setData([
                    "id": relationshipID,
                    "targetUID": uid,
                    "normalizedEmail": registry.normalizedEmail,
                    "role": role.rawValue,
                    "cohortID": cohortID,
                    "programmeID": programmeID,
                    "coordinatorID": coordinatorID,
                    "createdAt": now
                ], forDocument: operationRef)
                return changed ? "access_granted" : "already_active"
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

    private nonisolated static func failure(_ error: ServiceError) -> NSError {
        NSError(domain: "AcademicAccess", code: 1,
                userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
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
        case .duplicateRegistryEntry: "duplicate_registry_entry"
        case .registryDisabled: "registry_disabled"
        case .roleNotPermitted: "role_not_permitted"
        case .accountConflict: "account_conflict"
        }
    }
}
