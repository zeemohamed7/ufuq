import SwiftUI

struct ProfileView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if authentication.role == .student, let account = authentication.account {
            StudentProfileView(account: account).id(account.id)
        } else if authentication.role == .coordinator, let account = authentication.account {
            CoordinatorProfileView(account: account).id(account.id)
        } else if authentication.role == .industryPartner, let account = authentication.account {
            PartnerProfileView(account: account).id(account.id)
        } else {
            accountList
        }
    }

    private var accountList: some View {
        WorkspaceList(title: "Profile") {
            if let account = authentication.account {
                ProfileIdentityHeader(
                    account: account,
                    details: [authentication.role?.title ?? "Account", account.email]
                )
                if Set(account.roles).count > 1 {
                    UfuqGlassCard {
                        Text("Switch workspace").font(.headline)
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
                    }
                }
                if let error = authentication.errorMessage {
                    UfuqGlassCard {
                        Label("Unable to Complete the Account Action", systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text(error).foregroundStyle(UfuqTheme.secondaryText)
                        Text("Try the action again. Contact your coordinator if the problem continues.").font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
                UfuqGlassCard {
                    Button("Sign out", role: .destructive) { authentication.signOut() }
                        .frame(minHeight: 44)
                }
            }
        }
    }
}
