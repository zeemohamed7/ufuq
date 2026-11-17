import SwiftUI

struct ProfileView: View {
    @Environment(DemoSession.self) private var session
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        List {
            if let account = authentication.account {
                Section("Your account") {
                    Text(account.displayName).font(.headline)
                    Text(account.email)
                    Label(authentication.role?.title ?? "Account", systemImage: "person.crop.circle")
                }
                if Set(account.roles).count > 1 {
                    Section("Assigned roles") {
                        ForEach(Array(Set(account.roles)).sorted { $0.rawValue < $1.rawValue }, id: \.self) { role in
                            Button(role.title) { authentication.selectRole(role) }
                        }
                    }
                }
                if let error = authentication.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
                Button("Sign out", role: .destructive) { authentication.signOut() }
            } else {
                Section("Demo session") {
                    Label(session.role?.title ?? "Guest", systemImage: "person.crop.circle")
                    Text("You are exploring sample content. Changes are not saved to Firebase.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button("Return to sign in", role: .destructive) { session.signOut() }
                }
            }
        }.scrollContentBackground(.hidden).background(UfuqTheme.background).navigationTitle("Profile")
    }
}
