import SwiftUI
import UfuqModels

@MainActor
@Observable
final class AuthenticatedSession {
    private(set) var account: UserAccount?
    private(set) var role: UserRole?
    private(set) var busy = false
    private(set) var signingIn = false
    private(set) var sendingPasswordReset = false
    private(set) var partnerOnboarding = false
    private(set) var partnerRegistration: IndustryPartnerRegistration?
    private(set) var statusMessage: String?
    private let registrationService = FirebasePartnerRegistrationService()
    var errorMessage: String?
    private let service = FirebaseAccountService()

    func signIn(email: String, password: String) async {
        guard !busy else { return }
        busy = true
        signingIn = true
        errorMessage = nil
        statusMessage = nil
        defer {
            busy = false
            signingIn = false
        }
        do {
            let verified = try await service.signIn(email: email, password: password)
            apply(verified)
        } catch {
            account = nil
            role = nil
            errorMessage = FriendlyAuthError.message(for: error)
        }
    }

    func requestPasswordReset(email: String) async {
        guard !busy else { return }
        busy = true
        sendingPasswordReset = true
        errorMessage = nil
        statusMessage = nil
        defer {
            busy = false
            sendingPasswordReset = false
        }
        do {
            try await service.sendPasswordReset(email: email)
            statusMessage = "If an account exists for that email, password reset instructions have been sent."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func registerPartner(_ draft: PartnerRegistrationDraft, password: String) async {
        guard !busy else { return }
        busy = true; errorMessage = nil; statusMessage = nil
        defer { busy = false }
        do {
            let request = try await registrationService.register(draft, password: password)
            apply(.partner(request))
            do { try await registrationService.sendVerification() }
            catch { errorMessage = "Registration saved. Email verification could not be sent: " + error.localizedDescription }
        } catch { errorMessage = error.localizedDescription }
    }

    func refreshPartnerRegistration() async {
        guard !busy else { return }
        busy = true; errorMessage = nil
        defer { busy = false }
        do {
            try await registrationService.refreshIdentity()
            if let access = try await service.restoreAccess() { apply(access) }
        } catch { errorMessage = error.localizedDescription }
    }

    func updatePartnerRegistration(_ original: IndustryPartnerRegistration, draft: PartnerRegistrationDraft) async -> Bool {
        guard !busy else { return false }
        busy = true; errorMessage = nil
        defer { busy = false }
        do {
            partnerRegistration = try await registrationService.updatePending(original, draft: draft)
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }

    func resendVerification() async -> Bool {
        guard !busy else { return false }
        busy = true; errorMessage = nil
        defer { busy = false }
        do { try await registrationService.sendVerification(); return true }
        catch { errorMessage = error.localizedDescription; return false }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        defer { busy = false }
        do { if let access = try await service.restoreAccess() { apply(access) } }
        catch { errorMessage = error.localizedDescription }
    }

    private func apply(_ access: FirebaseAccountService.Access) {
        switch access {
        case .active(let verified):
            account = verified; role = verified.roles.first
            partnerOnboarding = false; partnerRegistration = nil
            if role != .student {
                ProgressWidgetBridge.clearForNonStudentOrSignedOut()
            }
        case .partner(let request):
            account = nil; role = nil
            partnerOnboarding = true; partnerRegistration = request
            ProgressWidgetBridge.clearForNonStudentOrSignedOut()
        }
    }

    func updateStudentName(_ proposedName: String) async throws {
        guard role == .student, let uid = account?.id else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        try await service.updateDisplayName(name)
        guard account?.id == uid else { return }
        account?.displayName = name
    }

    func updateCoordinatorName(_ proposedName: String, introduction: String? = nil) async throws {
        guard role == .coordinator, let uid = account?.id else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        try await service.updateDisplayName(name, coordinatorIntroduction: introduction?.trimmingCharacters(in: .whitespacesAndNewlines))
        guard account?.id == uid else { return }
        account?.displayName = name
        if let introduction { account?.introduction = introduction.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Updates the signed-in person's name or "About me" after a save, so every screen shows it straight away.
    func updateLocalProfile(displayName: String?, introduction: String?) {
        if let displayName { account?.displayName = displayName }
        if let introduction { account?.introduction = introduction }
    }

    func updateProfilePhoto(_ data: Data) async throws {
        guard let uid = account?.id, let selectedRole = role,
              ProfilePhotoPolicy.uploadPreset(for: selectedRole) != nil else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        let image = try await FirebaseProfilePhotoService().uploadAndSave(data, uid: uid, role: selectedRole)
        guard account?.id == uid else { return }
        account?.avatar = image
    }

    func removeProfilePhoto() async throws {
        guard let uid = account?.id, let selectedRole = role,
              ProfilePhotoPolicy.uploadPreset(for: selectedRole) != nil else {
            throw FirebaseAccountService.ServiceError.accessNotProvisioned
        }
        try await FirebaseProfilePhotoService().remove(uid: uid)
        guard account?.id == uid else { return }
        account?.avatar = nil
    }

    func selectRole(_ selected: UserRole) {
        guard account?.roles.contains(selected) == true else { return }
        role = selected
        if selected != .student {
            ProgressWidgetBridge.clearForNonStudentOrSignedOut()
        }
    }

    func signOut() {
        do {
            try service.signOut()
            account = nil
            role = nil
            errorMessage = nil
            statusMessage = nil
            partnerOnboarding = false
            partnerRegistration = nil
            ProgressWidgetBridge.clearForNonStudentOrSignedOut()
            SystemNotificationService.shared.handleSignOut()
        } catch { errorMessage = error.localizedDescription }
    }
}
