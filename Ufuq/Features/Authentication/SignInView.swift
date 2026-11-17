import SwiftUI

struct SignInView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var email = ""
    @State private var password = ""
    @State private var showingDemo = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Image("UfuqLogo").resizable().scaledToFit().frame(width: 120, height: 80)
                        .accessibilityHidden(true)
                    Text("Welcome back!").font(.largeTitle.bold())
                    Text("Sign in to discover opportunities and continue your journey.")
                        .foregroundStyle(.secondary)
                    UfuqCard {
                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress).textContentType(.username)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        SecureField("Password", text: $password)
                            .textContentType(.password).textFieldStyle(.roundedBorder)
                        if let error = authentication.errorMessage {
                            Text(error).font(.footnote).foregroundStyle(.red)
                        }
                        if FirebaseBootstrap.status != .ready {
                            Text("Firebase is not configured. Demo mode is still available.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button {
                            Task {
                                await authentication.signIn(email: email, password: password)
                                password = ""
                            }
                        } label: {
                            HStack {
                                Text("Sign in")
                                if authentication.busy { ProgressView() }
                            }.frame(maxWidth: .infinity).padding(8)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(authentication.busy || FirebaseBootstrap.status != .ready || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                    }
                    .disabled(authentication.busy)
                    Button("Explore demo instead") { showingDemo = authentication.beginDemo() }
                        .disabled(authentication.busy)
                    Text("Need access? Contact your coordinator to activate your account.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(24).foregroundStyle(UfuqTheme.ink)
            }.background(UfuqTheme.background)
            .sheet(isPresented: $showingDemo) { DemoWelcomeView() }
        }
    }
}
