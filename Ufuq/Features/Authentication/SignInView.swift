import SwiftUI

struct SignInView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var email = ""
    @State private var password = ""
    @State private var showingDemo = false

    @FocusState private var focusedField: Field?
    private enum Field { case email, password }

    private var canSignIn: Bool {
        !authentication.busy && FirebaseBootstrap.status == .ready
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private func signIn() {
        guard canSignIn else { return }
        focusedField = nil
        Task {
            await authentication.signIn(email: email, password: password)
            password = ""
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    Image("UfuqLogo").resizable().scaledToFit().frame(width: 120, height: 80)
                        .accessibilityHidden(true)
                    Text("Sign in to Ufuq").font(.largeTitle.bold())
                    Text("Sign in to discover opportunities and continue your journey.")
                        .foregroundStyle(.secondary)
                    UfuqCard {
                        Text("Email").font(.subheadline.weight(.semibold))
                        TextField("you@example.com", text: $email)
                            .accessibilityLabel("Email")
                            .focused($focusedField, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .password }
                            .keyboardType(.emailAddress).textContentType(.username)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        Text("Password").font(.subheadline.weight(.semibold))
                        SecureField("Enter your password", text: $password)
                            .accessibilityLabel("Password")
                            .focused($focusedField, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { signIn() }
                            .textContentType(.password).textFieldStyle(.roundedBorder)
                        if let error = authentication.errorMessage {
                            Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(UfuqTheme.ink)
                        }
                        if FirebaseBootstrap.status != .ready {
                            Text("Firebase is not configured. Demo mode is still available.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button(action: signIn) {
                            HStack {
                                Text(authentication.busy ? "Signing in…" : "Sign in")
                                if authentication.busy { ProgressView().tint(UfuqTheme.ink) }
                            }.frame(maxWidth: .infinity)
                        }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                        .disabled(!canSignIn)
                    }
                    .disabled(authentication.busy)
                    Button("Explore demo instead") { showingDemo = authentication.beginDemo() }
                        .frame(minHeight: 44)
                        .disabled(authentication.busy)
                    Text("Need access? Contact your coordinator to activate your account.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
            }.scrollDismissesKeyboard(.interactively).background(UfuqTheme.background)
            .sheet(isPresented: $showingDemo) { DemoWelcomeView() }
        }
    }
}
