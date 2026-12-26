#if DEBUG
import SwiftUI
import FirebaseAuth
import FirebaseFirestore

/// Developer-only smoke test. Does not write cloud records.
struct FirebaseCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var checking = false
    @State private var result: String?
    @State private var succeeded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("App Configuration") {
                    Label(configurationMessage,
                          systemImage: FirebaseBootstrap.status == .ready ? "checkmark.circle" : "exclamationmark.triangle")
                    Text("Configured means the local file loaded. Run the account check below to test the live connection.")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
                Section("Development Account") {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password).textContentType(.password)
                    Button {
                        Task { await runCheck() }
                    } label: {
                        HStack {
                            Text("Test sign-in and account access")
                            if checking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(checking || FirebaseBootstrap.status != .ready || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                }
                .disabled(checking)
                if let result {
                    Section("Result") {
                        Label(succeeded ? "Check passed" : "Check failed",
                              systemImage: succeeded ? "checkmark.circle" : "exclamationmark.triangle")
                        Text(result).textSelection(.enabled)
                    }
                }
                Section {
                    Text("This checks Firebase Authentication and reads only your users/{UID} account document. It does not create records, deploy rules, or enter the app. It signs out afterwards and clears the password.")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background { WorkspaceBackground() }
            .navigationTitle("Firebase Check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(checking)
                }
            }
            .interactiveDismissDisabled(checking)
        }
    }

    private var configurationMessage: String {
        switch FirebaseBootstrap.status {
        case .ready: "Firebase configuration loaded"
        case .notConfigured: "GoogleService-Info.plist is missing from the app"
        case .invalidConfiguration: "Firebase configuration is invalid or the bundle ID does not match"
        }
    }

    @MainActor
    private func runCheck() async {
        checking = true
        result = nil
        succeeded = false
        let service = FirebaseAccountService()
        defer { password = ""; checking = false }
        do {
            let access = try await service.signIn(email: email, password: password)
            try service.signOut()
            succeeded = true
            switch access {
            case .active(let account):
                result = "Authentication succeeded. Firestore returned an active account for \(account.displayName). Assigned roles: \(account.roles.map(\.rawValue).joined(separator: ", ")). Signed out successfully."
            case .partner(let registration):
                result = "Authentication succeeded. Partner registration: \(registration?.status.rawValue ?? "incomplete"). No active role was granted. Signed out successfully."
            }
        } catch {
            let nsError = error as NSError
            if nsError.domain == AuthErrorDomain {
                result = "Authentication failed. Check the email/password, that Email/Password is enabled, and that the test account exists.\n\n\(error.localizedDescription)"
            } else if nsError.domain == FirestoreErrorDomain {
                result = "Authentication succeeded, but the Firestore account read failed. Check that the default database exists and the deployed rules allow the signed-in user to get their own users/{UID} document.\n\n\(error.localizedDescription)"
            } else if error is DecodingError {
                result = "Authentication succeeded and the account document was read, but its fields do not match UserAccount. Check the field names and types in docs/FIREBASE_SETUP.md, including timestamp dates and the roles array."
            } else {
                result = error.localizedDescription
            }
            do { try service.signOut() }
            catch { result = (result ?? "Check failed.") + "\nSign-out also failed. Restart the app before continuing." }
        }
    }
}
#endif
