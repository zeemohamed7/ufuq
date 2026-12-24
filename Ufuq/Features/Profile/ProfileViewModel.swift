import FirebaseFirestore
import Foundation
import Observation
import UfuqModels

@MainActor
@Observable
final class ProfileViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var account: UserAccount

    func refreshName(_ name: String) { account.displayName = name }
    private(set) var profile: StudentProfile?   // nil = no profile document yet
    private(set) var state: LoadState = .loading

    init(account: UserAccount) { self.account = account }

    func load() async {
        state = .loading
        do {
            let document = try await Firestore.firestore()
                .collection("studentProfiles").document(account.id)
                .getDocument(source: .server)
            if document.exists {
                let value = try document.data(as: StudentProfile.self)
                guard value.id == account.id else {
                    state = .failed("Your profile has an invalid ID.")
                    return
                }
                profile = value
            } else {
                profile = nil
            }
            state = .loaded
        } catch {
            // A permission error must not look like "no profile yet".
            state = .failed(error.localizedDescription)
        }
    }

    //Initials for round avatar
    var initials: String {
        account.displayName.split(separator: " ").prefix(2)
            .compactMap { $0.first }.map(String.init).joined().uppercased()
    }

    // "ID0001 · Bachelor of ICT", shown under the name (Figma)
    var studentLine: String? {
        guard let profile else { return nil }
        guard let number = profile.studentNumber, !number.isEmpty else { return profile.programme }
        return "\(number) · \(profile.programme)"
    }
    
    // MARK: - E1diting (for the Edit profile & CV screen)

    static let introductionLimit = 300

    var draftEmail = ""
    var draftIntroduction = ""
    var draftInterests = ""            // typed like "Mobile apps, Accessibility"
    var draftSkills: Set<SkillCluster> = []
    var draftGoal: SkillCluster?
    var draftConsent = false
    var draftGitHub = ""
    var draftLinkedIn = ""

    var githubError: String? { linkError(draftGitHub, kind: .github, site: "GitHub") }
    var linkedInError: String? { linkError(draftLinkedIn, kind: .linkedIn, site: "LinkedIn") }

    private func linkError(_ text: String, kind: ProfileLinkKind, site: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        return ProfileLink.normalized(trimmed, kind: kind) == nil
            ? "Enter a valid \(site) profile link." : nil
    }
    private(set) var saving = false
    private(set) var saveError: String?

    private var parsedInterests: [String] {
        draftInterests.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var trimmedEmail: String {
        draftEmail.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSave: Bool {
        !saving && profile != nil
            && draftIntroduction.count <= Self.introductionLimit
            && trimmedEmail.contains("@") && trimmedEmail.count <= 254
            && parsedInterests.count <= 30
            && githubError == nil && linkedInError == nil
        
    }

    // Copy the saved profile into the form fields.
    func startEditing() {
        guard let profile else { return }
        draftEmail = profile.contactEmail
        draftIntroduction = profile.introduction
        draftInterests = profile.interests.joined(separator: ", ")
        draftSkills = Set(profile.skills)
        draftGoal = profile.developmentGoal
        draftConsent = profile.recommendationConsent
        draftGitHub = profile.githubURL ?? ""
        draftLinkedIn = profile.linkedInURL ?? ""
        saveError = nil
    }

    // Save only the fields students may edit (matches firestore.rules).
    func save() async -> Bool {
        guard canSave else { return false }
        saving = true
        saveError = nil
        defer { saving = false }

        let email = trimmedEmail
        let interests = parsedInterests
        let skills = SkillCluster.allCases.filter { draftSkills.contains($0) }
        var fields: [String: Any] = [
            "contactEmail": email,
            "introduction": draftIntroduction,
            "interests": interests,
            "skills": skills.map(\.rawValue),
            "recommendationConsent": draftConsent,
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if let goal = draftGoal {
            fields["developmentGoal"] = goal.rawValue
        } else {
            fields["developmentGoal"] = FieldValue.delete()
        }
        // Only touch the link fields when they changed, so saving other
        // profile fields keeps working until the rules are deployed.
        let github = ProfileLink.normalized(draftGitHub, kind: .github)
        let linkedIn = ProfileLink.normalized(draftLinkedIn, kind: .linkedIn)
        if github != profile?.githubURL {
            if let github { fields["githubURL"] = github } else { fields["githubURL"] = FieldValue.delete() }
        }
        if linkedIn != profile?.linkedInURL {
            if let linkedIn { fields["linkedInURL"] = linkedIn } else { fields["linkedInURL"] = FieldValue.delete() }
        }

        do {
            try await Firestore.firestore().collection("studentProfiles")
                .document(account.id).updateData(fields)
            // Show what was saved without reloading.
            profile?.contactEmail = email
            profile?.introduction = draftIntroduction
            profile?.interests = interests
            profile?.skills = skills
            profile?.developmentGoal = draftGoal
            profile?.recommendationConsent = draftConsent
            profile?.updatedAt = Date()
            profile?.githubURL = github
            profile?.linkedInURL = linkedIn
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }
    func setRecommendationConsent(_ enabled: Bool) async -> Bool {
        guard !saving, profile != nil else { return false }
        saving = true
        saveError = nil
        defer { saving = false }
        do {
            try await Firestore.firestore().collection("studentProfiles").document(account.id)
                .updateData(["recommendationConsent": enabled, "updatedAt": FieldValue.serverTimestamp()])
            profile?.recommendationConsent = enabled
            profile?.updatedAt = Date()
            draftConsent = enabled
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    // MARK: - CV upload 

    private(set) var pendingCV: UfuqModels.DocumentReference?
    private(set) var uploadingCV = false
    private(set) var cvError: String?

    func uploadCV(_ file: CVFile) async {
        guard profile != nil else {
            cvError = "Your student profile isn't set up yet."
            return
        }
        uploadingCV = true
        cvError = nil
        defer { uploadingCV = false }
        do {
            pendingCV = try await FirebaseCVService().upload(file, uid: account.id)
        } catch {
            cvError = "CV upload failed; your profile was not changed. \(error.localizedDescription)"
            return
        }
        await savePendingCV()
    }

    // Also used for "Retry" when the upload worked but the profile save failed.
    func savePendingCV() async {
        guard let uploaded = pendingCV else { return }
        uploadingCV = true
        defer { uploadingCV = false }
        do {
            let metadata = try Firestore.Encoder().encode(uploaded)
            try await Firestore.firestore().collection("studentProfiles")
                .document(account.id)
                .updateData(["cv": metadata, "updatedAt": FieldValue.serverTimestamp()])
            profile?.cv = uploaded
            pendingCV = nil
            cvError = nil
        } catch {
            cvError = "Your PDF uploaded, but saving it to your profile failed. Retry saving. \(error.localizedDescription)"
        }
    }
}
