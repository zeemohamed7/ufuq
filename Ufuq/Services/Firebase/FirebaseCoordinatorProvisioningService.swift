import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import Foundation
import UfuqModels

struct CoordinatorAcademicCatalogue: Sendable {
    let programmes: [Programme]
    let cohorts: [Cohort]
}

@MainActor
final class FirebaseCoordinatorProvisioningService {
    enum ServiceError: LocalizedError {
        case invalidRole
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case .invalidRole: "Only students and academic supervisors can be provisioned here."
            case .invalidResponse: "Firebase returned an invalid provisioning response."
            }
        }
    }

    struct Result: Sendable {
        let email: String
        let status: String
        let errorCode: String?
        let message: String?
    }

    private let functions = Functions.functions(region: "us-central1")

    func catalogue() async throws -> CoordinatorAcademicCatalogue {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }

        let db = Firestore.firestore()
        let accessSnapshot = try await db.collection("coordinatorAccess").document(uid)
            .getDocument(source: .server)
        guard accessSnapshot.exists else { throw FirebaseAccountService.ServiceError.accessNotProvisioned }
        let access = try accessSnapshot.data(as: CoordinatorAccess.self)
        guard access.id == uid else { throw ServiceError.invalidResponse }

        var cohorts = [Cohort]()
        for cohortID in Set(access.cohortIDs).sorted() {
            let snapshot = try await db.collection("cohorts").document(cohortID)
                .getDocument(source: .server)
            guard snapshot.exists else { throw ServiceError.invalidResponse }
            let cohort = try snapshot.data(as: Cohort.self)
            guard cohort.id == cohortID else { throw ServiceError.invalidResponse }
            if cohort.isActive { cohorts.append(cohort) }
        }

        let programmeIDs = Set((access.programmeIDs ?? []) + cohorts.map(\.programmeID)).sorted()
        var programmes = [Programme]()
        for programmeID in programmeIDs {
            let snapshot = try await db.collection("programmes").document(programmeID)
                .getDocument(source: .server)
            guard snapshot.exists else { throw ServiceError.invalidResponse }
            let programme = try snapshot.data(as: Programme.self)
            guard programme.id == programmeID else { throw ServiceError.invalidResponse }
            if programme.isActive { programmes.append(programme) }
        }

        let activeProgrammeIDs = Set(programmes.map(\.id))
        cohorts = cohorts.filter { activeProgrammeIDs.contains($0.programmeID) }
        return CoordinatorAcademicCatalogue(programmes: programmes, cohorts: cohorts)
    }

    func createCohort(programmeID: String, name: String, academicYear: String,
                      requestID: String = UUID().uuidString) async throws -> String {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        let response = try await functions.httpsCallable("createCohort").call([
            "requestID": requestID,
            "programmeID": programmeID,
            "name": name,
            "academicYear": academicYear
        ])
        guard let payload = response.data as? [String: Any],
              let cohortID = payload["cohortID"] as? String,
              !cohortID.isEmpty else {
            throw ServiceError.invalidResponse
        }
        return cohortID
    }

    func updateCohort(_ cohort: Cohort, name: String, academicYear: String,
                      isActive: Bool, requestID: String = UUID().uuidString) async throws {
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        _ = try await functions.httpsCallable("updateCohort").call([
            "requestID": requestID,
            "cohortID": cohort.id,
            "name": name,
            "academicYear": academicYear,
            "isActive": isActive
        ])
    }

    func provision(role: UserRole, cohortID: String, emails: [String],
                   requestID: String = UUID().uuidString) async throws -> [Result] {
        guard role == .student || role == .supervisor else { throw ServiceError.invalidRole }
        guard FirebaseBootstrap.status == .ready else {
            throw FirebaseAccountService.ServiceError.notConfigured
        }
        guard Auth.auth().currentUser != nil else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }

        let response = try await functions.httpsCallable("provisionAcademicAccounts").call([
            "requestID": requestID,
            "role": role.rawValue,
            "cohortID": cohortID,
            "emails": emails
        ])
        guard let payload = response.data as? [String: Any],
              let rows = payload["results"] as? [[String: Any]] else {
            throw ServiceError.invalidResponse
        }
        return try rows.map { row in
            guard let email = row["email"] as? String,
                  let status = row["status"] as? String else {
                throw ServiceError.invalidResponse
            }
            return Result(email: email, status: status,
                          errorCode: row["errorCode"] as? String,
                          message: row["message"] as? String)
        }
    }
}
