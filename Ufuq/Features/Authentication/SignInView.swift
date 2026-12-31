import SwiftUI
import UfuqModels

struct SignInView: View {

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.openURL) private var openURL
    @State private var showsAccessHelp = false
    @State private var mailUnavailable = false
    @State private var formHeight: CGFloat = 0
    @State private var email = ""
    @State private var password = ""
    @State private var showsPassword = false
    @State private var showsEmailPrompt = false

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

    private func validateEmail() -> Bool {
        guard EmailRecipient.isValidAccountAddress(email) else {
            focusedField = nil
            showsEmailPrompt = true
            return false
        }
        return true
    }

    private func signIn() {
        guard canSignIn, validateEmail() else { return }

        focusedField = nil

        Task {
            await authentication.signIn(
                email: email,
                password: password
            )

            password = ""
            showsPassword = false
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let compact = geometry.size.height < 680
                let editingWithLimitedSpace = focusedField != nil && geometry.size.height < 440
                // Give the form its intrinsic height first. Only the artwork shrinks.
                let heroHeight = min(300, max(0, geometry.size.height - formHeight))

                ScrollView {
                    if heroHeight >= 72 {
                        OrbitHeroView(isPaused: scenePhase != .active)
                            .frame(height: heroHeight)
                            .clipped()
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        if !editingWithLimitedSpace {
                            Text("Welcome Back")
                                .font(.largeTitle.bold())
                                .accessibilityAddTraits(.isHeader)

                            Text("Sign in to continue your journey.")
                                .font(.body)
                                .foregroundStyle(UfuqTheme.secondaryText)
                                .padding(.top, 4)
                        }

                        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Email")
                                    .font(.subheadline.weight(.semibold))

                                HStack(spacing: 12) {
                                    Image(systemName: "envelope")
                                        .foregroundStyle(UfuqTheme.secondaryText)
                                        .accessibilityHidden(true)

                                    TextField("name@example.com", text: $email, prompt: Text(verbatim: "name@example.com").foregroundStyle(UfuqTheme.secondaryText))
                                        .accessibilityLabel("Email")
                                        .focused($focusedField, equals: .email)
                                        .submitLabel(.next)
                                        .onSubmit { focusedField = .password }
                                        .keyboardType(.emailAddress)
                                        .textContentType(.username)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .foregroundStyle(UfuqTheme.ink)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: compact ? 48 : 58)
                                .ufuqGlass(radius: 14)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(fieldBorder(for: .email), lineWidth: 1)
                                }
                                .tint(UfuqTheme.action)
                                .validationShake(authentication.errorMessage)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                Text("Password")
                                    .font(.subheadline.weight(.semibold))

                                HStack(spacing: 12) {
                                    Image(systemName: "lock")
                                        .foregroundStyle(UfuqTheme.secondaryText)
                                        .accessibilityHidden(true)

                                    Group {
                                        if showsPassword {
                                            TextField("Password", text: $password, prompt: Text("Password").foregroundStyle(UfuqTheme.secondaryText))
                                        } else {
                                            SecureField("Password", text: $password, prompt: Text("Password").foregroundStyle(UfuqTheme.secondaryText))
                                        }
                                    }
                                    .accessibilityLabel("Password")
                                    .focused($focusedField, equals: .password)
                                    .submitLabel(.go)
                                    .onSubmit(signIn)
                                    .textContentType(.password)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .foregroundStyle(UfuqTheme.ink)

                                    Button {
                                        showsPassword.toggle()
                                    } label: {
                                        Image(systemName: showsPassword ? "eye.slash" : "eye")
                                            .foregroundStyle(UfuqTheme.secondaryText)
                                            .frame(minWidth: 44, minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(showsPassword ? "Hide password" : "Show password")
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: compact ? 48 : 58)
                                .ufuqGlass(radius: 14)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(fieldBorder(for: .password), lineWidth: 1)
                                }
                                .validationShake(authentication.errorMessage)
                                .tint(UfuqTheme.action)

                                HStack {
                                    Spacer()
                                    Button {
                                        guard validateEmail() else { return }

                                        focusedField = nil
                                        Task {
                                            await authentication.requestPasswordReset(email: email)
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(
                                                authentication.sendingPasswordReset
                                                    ? "Sending…"
                                                    : "Forgot password?"
                                            )
                                            if authentication.sendingPasswordReset {
                                                ProgressView()
                                                    .controlSize(.mini)
                                            }
                                        }
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UfuqTheme.action)
                                    .disabled(
                                        authentication.busy ||
                                        FirebaseBootstrap.status != .ready
                                    )
                                }
                            }

                            if let error = authentication.errorMessage {
                                Label(error, systemImage: "exclamationmark.circle")
                                    .font(.footnote)
                                    .foregroundStyle(UfuqTheme.destructive)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if authentication.sessionRestoreFailed {
                                Button {
                                    Task { await authentication.restore() }
                                } label: {
                                    HStack(spacing: 8) {
                                        Text(authentication.busy ? "Checking session…" : "Retry session check")
                                        if authentication.busy {
                                            ProgressView().controlSize(.mini)
                                        }
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                                .disabled(authentication.busy || FirebaseBootstrap.status != .ready)
                            }

                            if let status = authentication.statusMessage {
                                Label(status, systemImage: "envelope.badge")
                                    .font(.footnote)
                                    .foregroundStyle(UfuqTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if FirebaseBootstrap.status != .ready {
                                Text("Sign-in is unavailable because Firebase is not configured. Contact your coordinator.")
                                    .font(.footnote)
                                    .foregroundStyle(UfuqTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Button(action: signIn) {
                                HStack(spacing: 10) {
                                    Text(authentication.signingIn ? "Signing in…" : "Sign in")
                                    if authentication.signingIn {
                                        ProgressView().tint(UfuqTheme.onAction)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 54)
                            }
                            .buttonStyle(UfuqPrimaryButtonStyle())
                            .clipShape(Capsule())
                            .disabled(!canSignIn)
                            .padding(.top, 4)
                        }
                        .padding(.top, compact ? 12 : 28)
                        .disabled(authentication.busy)

                        if !editingWithLimitedSpace {
                            NavigationLink {
                                IndustryPartnerSignUpView(resuming: false)
                            } label: {
                                Text("Sign up as an industry partner")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UfuqTheme.action)
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.plain)
                            .disabled(authentication.busy)
                            .padding(.top, 8)

                            Button {
                                focusedField = nil
                                showsAccessHelp = true
                            } label: {
                                Text("Need access? \(Text("Contact your coordinator").fontWeight(.semibold).foregroundStyle(UfuqTheme.action))")
                                    .foregroundStyle(UfuqTheme.secondaryText)
                                    .font(.footnote)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.top, compact ? 0 : 42)
                        }
                    }
                    .padding(.horizontal, UfuqTheme.spacing)
                    .padding(.top, 12)
                    .padding(.bottom, UfuqTheme.spacing)
                    .frame(maxWidth: 520, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { formHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .foregroundStyle(UfuqTheme.ink)
                .background(alignment: .top) {
                    if heroHeight >= 72 {
                        OrbitHeroView.topColor(for: colorScheme)
                            .frame(height: geometry.safeAreaInsets.top + 1)
                            .offset(y: -geometry.safeAreaInsets.top)
                    }
                }
                .background(UfuqTheme.background.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
            }
        }
        .alert("Request Ufuq access", isPresented: $showsAccessHelp) {
            Button("Draft email") {
                var draft = URLComponents()
                draft.scheme = "mailto"
                draft.queryItems = [URLQueryItem(name: "subject", value: "Ufuq access request")]
                guard let url = draft.url else { mailUnavailable = true; return }
                openURL(url) { accepted in mailUnavailable = !accepted }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter your programme coordinator’s email address in the To field. Include your name, programme and university email so they can check your access.")
        }
        .alert("Mail unavailable", isPresented: $mailUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Use your university email app to ask your programme coordinator for Ufuq access.")
        }
        .alert(email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter your email" : "Check your email address", isPresented: $showsEmailPrompt) {
            Button("OK", role: .cancel) {
                focusedField = .email
            }
        } message: {
            Text("Enter an email address in the format name@example.com.")
        }
    }

    private func fieldBorder(for field: Field) -> Color {
        focusedField == field
            ? UfuqTheme.action.opacity(0.8)
            : UfuqTheme.ink.opacity(0.38)
    }
}

/// Decorative orbit artwork for authentication and other empty/success states.
/// Timeline-driven motion keeps the animation lightweight and naturally pauses
/// when the view is inactive or Reduce Motion is enabled.

private struct OrbitHeroView: View {
    let isPaused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    static func topColor(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.08, green: 0.08, blue: 0.22)
            : UfuqTheme.accent.opacity(0.2)
    }

    private struct Planet {
        let asset: String
        let size: CGFloat
        let orbit: Int
        let duration: TimeInterval
        let phase: Double
    }

    private let planets = [
        Planet(asset: "JourneyOrbit", size: 30, orbit: 0, duration: 14, phase: 0.18),
        Planet(asset: "JourneyCheckpoint", size: 24, orbit: 1, duration: 26, phase: 0.62),
        Planet(asset: "JourneyFinalOrbit", size: 34, orbit: 2, duration: 40, phase: 0.38),
        Planet(asset: "JourneyLanding", size: 18, orbit: 1, duration: 26, phase: 0.12)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused || reduceMotion)) { context in

            GeometryReader { geometry in
                let size = geometry.size
                ZStack {
                    LinearGradient(
                        colors: [
                            Self.topColor(for: colorScheme),
                            UfuqTheme.background
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .background(UfuqTheme.background)
                    stars(in: size)
                    orbit(width: size.width * 0.80, height: size.height * 0.34, rotation: -12)
                    orbit(width: size.width * 0.60, height: size.height * 0.25, rotation: 12)
                    orbit(width: size.width * 0.40, height: size.height * 0.16, rotation: -8)
                    ForEach(planets.indices, id: \.self) { index in
                        let planet = planets[index]
                        let progress = reduceMotion || isPaused ? planet.phase : (context.date.timeIntervalSinceReferenceDate / planet.duration + planet.phase).truncatingRemainder(dividingBy: 1)
                        planetView(planet, progress: progress, in: size)
                    }
                    Image("UfuqLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 48)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func stars(in size: CGSize) -> some View {
        Canvas { context, canvasSize in
            let points: [(CGFloat, CGFloat, CGFloat)] = [
                (0.08, 0.18, 2), (0.18, 0.68, 1.5), (0.28, 0.28, 1), (0.42, 0.12, 1.5),
                (0.54, 0.74, 1), (0.68, 0.22, 1.5), (0.82, 0.58, 2), (0.92, 0.30, 1),
                (0.12, 0.48, 1), (0.76, 0.82, 1)
            ]
            for (x, y, radius) in points {
                let rect = CGRect(x: canvasSize.width * x - radius, y: canvasSize.height * y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(colorScheme == .dark ? .white.opacity(0.7) : UfuqTheme.action.opacity(0.4)))
            }
        }
    }

    private func orbit(width: CGFloat, height: CGFloat, rotation: Double) -> some View {
        Ellipse()
            .stroke(style: StrokeStyle(lineWidth: colorScheme == .dark ? 1 : 1.25,
                                      lineCap: .round, dash: [1, 6]))
            .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.25) : UfuqTheme.action.opacity(0.5))
            .frame(width: width, height: height).rotationEffect(.degrees(rotation))
    }

    private func planetView(_ planet: Planet, progress: Double, in size: CGSize) -> some View {
        let orbitWidths = [size.width * 0.40, size.width * 0.60, size.width * 0.80]
        let orbitHeights = [size.height * 0.16, size.height * 0.25, size.height * 0.34]
        let angle = progress * 2 * Double.pi
        let x = cos(angle) * orbitWidths[planet.orbit] / 2
        let y = sin(angle) * orbitHeights[planet.orbit] / 2
        return Image(planet.asset).resizable().scaledToFit().frame(width: planet.size, height: planet.size)
            .position(x: size.width / 2 + x, y: size.height / 2 + y)
    }
}
