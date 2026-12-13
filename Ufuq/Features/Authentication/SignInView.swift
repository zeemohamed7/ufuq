import SwiftUI

struct SignInView: View {

    @Environment(AuthenticatedSession.self) private var authentication

    @State private var email = ""
    @State private var password = ""

    @FocusState private var focusedField: Field?

    private enum Field {
        case email
        case password
    }

    private var canSignIn: Bool {
        !authentication.busy &&
        FirebaseBootstrap.status == .ready &&
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !password.isEmpty
    }

    private func signIn() {
        guard canSignIn else { return }

        focusedField = nil

        Task {
            await authentication.signIn(
                email: email,
                password: password
            )

            password = ""
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(
                    alignment: .leading,
                    spacing: UfuqTheme.spacing
                ) {

                    Image("UfuqLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 120, height: 80)
                        .accessibilityHidden(true)

                    Text("Sign in to Ufuq")
                        .font(.largeTitle.bold())

                    Text("Sign in to discover opportunities and continue your journey.")
                        .foregroundStyle(.secondary)

                    UfuqCard {

                        Text("Email")
                            .font(.subheadline.weight(.semibold))

                        ZStack(alignment: .leading) {
                            if email.isEmpty {
                                Text("you@example.com")
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)
                                    .allowsHitTesting(false)
                            }

                            TextField("", text: $email)
                                .accessibilityLabel("Email")
                                .focused($focusedField, equals: .email)
                                .submitLabel(.next)
                                .onSubmit {
                                    focusedField = .password
                                }
                                .keyboardType(.emailAddress)
                                .textContentType(.username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(UfuqTheme.ink)
                                .padding(.horizontal, 12)
                        }
                        .frame(height: 48)
                        .background(Color.black)
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: 8,
                                style: .continuous
                            )
                        )
                        .tint(UfuqTheme.ink)

                        Text("Password")
                            .font(.subheadline.weight(.semibold))

                        ZStack(alignment: .leading) {
                            if password.isEmpty {
                                Text("Enter your password")
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)
                                    .allowsHitTesting(false)
                            }

                            SecureField("", text: $password)
                                .accessibilityLabel("Password")
                                .focused($focusedField, equals: .password)
                                .submitLabel(.go)
                                .onSubmit {
                                    signIn()
                                }
                                .textContentType(.password)
                                .foregroundStyle(UfuqTheme.ink)
                                .padding(.horizontal, 12)
                        }
                        .frame(height: 48)
                        .background(Color.black)
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: 8,
                                style: .continuous
                            )
                        )
                        .tint(UfuqTheme.ink)

                        if let error = authentication.errorMessage {
                            Label(
                                error,
                                systemImage: "exclamationmark.circle"
                            )
                            .font(.footnote)
                            .foregroundStyle(UfuqTheme.ink)
                        }

                        if FirebaseBootstrap.status != .ready {
                            Text(
                                "Sign-in is unavailable because Firebase is not configured. Contact your coordinator."
                            )
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }

                        Button(action: signIn) {
                            HStack {
                                Text(
                                    authentication.busy
                                        ? "Signing in…"
                                        : "Sign in"
                                )

                                if authentication.busy {
                                    ProgressView()
                                        .tint(UfuqTheme.ink)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                        .disabled(!canSignIn)
                    }
                    .disabled(authentication.busy)

                    NavigationLink("Sign up as an industry partner") {
                        IndustryPartnerSignUpView(resuming: false)
                    }
                    .buttonStyle(WorkspaceActionStyle(pill: true))
                    .disabled(authentication.busy)

                    Text("Students and staff: contact your coordinator for access.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(UfuqTheme.spacing)
                .foregroundStyle(UfuqTheme.ink)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(UfuqTheme.background)
        }
    }
}
