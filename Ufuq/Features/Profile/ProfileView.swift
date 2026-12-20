import SwiftUI

struct ProfileView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if authentication.role == .student, let account = authentication.account {
            StudentProfileView(account: account).id(account.id)
        } else {
            accountList
        }
    }

    private var accountList: some View {
        List {
            if let account = authentication.account {
                Section("Your Account") {
                    Text(account.displayName).font(.headline)
                    Text(account.email)
                    Label(authentication.role?.title ?? "Account", systemImage: "person.crop.circle")
                }.listRowBackground(UfuqTheme.surface)
                if authentication.role == .student {
                    Section {
                        NavigationLink {
                            ApplicationsView()
                        } label: {
                            Label("My applications", systemImage: "doc.text")
                                .frame(minHeight: 44)
                        }
                    }.listRowBackground(UfuqTheme.surface)
                }
                if Set(account.roles).count > 1 {
                    Section("Switch Workspace") {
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
                        Label("Unable to Complete the Account Action", systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text(error).foregroundStyle(.secondary)
                        Text("Try the action again. Contact your coordinator if the problem continues.").font(.footnote).foregroundStyle(.secondary)
                    }.listRowBackground(UfuqTheme.surface)
                }
                Section {
                    Button("Sign out", role: .destructive) { authentication.signOut() }
                        .frame(minHeight: 44)
                }.listRowBackground(UfuqTheme.surface)
            }
        }.scrollContentBackground(.hidden).background { WorkspaceBackground() }.navigationTitle("Profile")
    }
}
