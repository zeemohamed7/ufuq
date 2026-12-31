import FirebaseAuth
import SwiftUI

struct PartnerOnboardingView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var verificationSent = false
    @State private var sendingVerification = false
    @State private var checkingStatus = false

    var body: some View {
        NavigationStack {
            Group {
                if let request = authentication.partnerRegistration {
                    WorkspacePage(title: "Partner Registration") {
                        let pendingTitle = request.emailVerifiedAt == nil ? "Verify your email" : "Pending Review"
                        UfuqCard {
                            Label(request.status == .rejected ? "Registration Not Approved" : (request.status == .approved ? "Registration Approved" : pendingTitle),
                                  systemImage: request.status == .rejected ? "xmark.circle" : "clock")
                                .font(.title2.weight(.semibold))
                            Text(request.organizationName).font(.headline)
                            Text(request.email).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                            if let reason = request.rejectionReason, request.status == .rejected {
                                Text(reason).font(.subheadline)
                            }
                        }
                        if request.status == .pending {
                            NavigationLink("Edit registration") {
                                IndustryPartnerSignUpView(resuming: true, editing: request)
                            }.buttonStyle(WorkspaceActionStyle(pill: true)).disabled(authentication.busy)
                        }
                        if request.status == .pending && request.emailVerifiedAt == nil {
                            if Auth.auth().currentUser?.isEmailVerified == true {
                                Text("Check registration status to finish syncing your verified email.")
                                    .font(.subheadline)
                            } else {
                                Text("After verifying your email, tap Check registration status to send your request for review.")
                                    .font(.subheadline)
                                Button(sendingVerification ? "Sending…" : (verificationSent ? "Send verification again" : "Send verification email")) {
                                    Task {
                                        sendingVerification = true
                                        defer { sendingVerification = false }
                                        verificationSent = await authentication.resendVerification()
                                    }
                                }.buttonStyle(WorkspaceActionStyle(pill: true)).disabled(authentication.busy)
                                if verificationSent { Text("Verification email sent.").font(.footnote).foregroundStyle(UfuqTheme.secondaryText) }
                            }
                        }
                        if let error = authentication.errorMessage {
                            Label(error, systemImage: "exclamationmark.circle").font(.footnote)
                        }
                        Button {
                            Task {
                                checkingStatus = true
                                defer { checkingStatus = false }
                                await authentication.refreshPartnerRegistration()
                            }
                        } label: {
                            Label(checkingStatus ? "Checking…" : "Check registration status",
                                  systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(DirectoryGlassButtonStyle())
                        .disabled(authentication.busy || checkingStatus)
                    }
                } else {
                    IndustryPartnerSignUpView(resuming: true)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Sign out", role: .destructive) { authentication.signOut() }
                    .buttonStyle(UfuqDestructiveButtonStyle())
                    .disabled(authentication.busy)
                    .frame(maxWidth: 650)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, UfuqTheme.spacing)
                    .padding(.vertical, UfuqTheme.contentSpacing)
                    .background(UfuqTheme.background)
            }
        }
    }
}
