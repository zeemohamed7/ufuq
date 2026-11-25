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
                }.listRowBackground(UfuqTheme.surface)
                if Set(account.roles).count > 1 {
                    Section("Assigned roles") {
                        ForEach(Array(Set(account.roles)).sorted { $0.rawValue < $1.rawValue }, id: \.self) { role in
                            Button {
                                authentication.selectRole(role)
                            } label: {
                                HStack(spacing: UfuqTheme.contentSpacing) {
                                    Text(role.title)
                                    Spacer(minLength: UfuqTheme.compactSpacing)
                                    if authentication.role == role {
                                        Image(systemName: "checkmark").font(.body.weight(.semibold))
                                            .accessibilityHidden(true)
                                    }
                                }.frame(minHeight: 44)
                            }
                            .accessibilityValue(authentication.role == role ? "Selected" : "Not selected")
                        }
                    }.listRowBackground(UfuqTheme.surface)
                }
                if let error = authentication.errorMessage {
                    Section {
                        Label("Unable to complete the account action", systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text(error).foregroundStyle(.secondary)
                        Text("Try the action again. Contact your coordinator if the problem continues.").font(.footnote).foregroundStyle(.secondary)
                    }.listRowBackground(UfuqTheme.surface)
                }
                Section {
                    Button("Sign out", role: .destructive) { authentication.signOut() }
                        .frame(minHeight: 44)
                }.listRowBackground(UfuqTheme.surface)
            } else {
                Section("Demo session") {
                    Label(session.role?.title ?? "Guest", systemImage: "person.crop.circle")
                    Text("You are exploring sample content. Changes are not saved to Firebase.")
                        .foregroundStyle(.secondary)
                }.listRowBackground(UfuqTheme.surface)
                Section {
                    Button("Return to sign in", role: .destructive) { session.signOut() }
                        .frame(minHeight: 44)
                }.listRowBackground(UfuqTheme.surface)
            }
        }.scrollContentBackground(.hidden).background(UfuqTheme.background).navigationTitle("Profile")
    }
}
