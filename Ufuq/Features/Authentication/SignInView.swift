import SwiftUI

struct SignInView: View {

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    @State private var email = ""
    @State private var password = ""
    @State private var showsPassword = false
    @State private var showsEmailPrompt = false
    @State private var contentHeight: CGFloat = 0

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
            GeometryReader { geometry in
                let compact = geometry.size.height < 680
                let heroHeight = min(300, max(0, geometry.size.height - (compact ? 420 : 490)))

                ScrollView {
                    VStack(spacing: 0) {
                        if heroHeight >= 72 {
                            OrbitHeroView(isPaused: focusedField != nil || scenePhase != .active)
                                .frame(height: heroHeight)
                                .clipped()
                        }

                        VStack(alignment: .leading, spacing: 0) {
                            Text("Welcome Back")
                                .font(.largeTitle.bold())
                                .accessibilityAddTraits(.isHeader)

                            Text("Sign in to continue your journey.")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)

                            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Email")
                                        .font(.subheadline.weight(.semibold))

                                    HStack(spacing: 12) {
                                        Image(systemName: "envelope")
                                            .foregroundStyle(.secondary)
                                            .accessibilityHidden(true)

                                        TextField("name@ufuq.com", text: $email)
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
                                    .background(
                                        UfuqTheme.surface,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(fieldBorder(for: .email), lineWidth: 1)
                                    }
                                    .tint(UfuqTheme.action)
                                }

                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("Password")
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Button {
                                            guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                                                focusedField = nil
                                                showsEmailPrompt = true
                                                return
                                            }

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
                                        }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UfuqTheme.action)
                                        .disabled(
                                            authentication.busy ||
                                            FirebaseBootstrap.status != .ready
                                        )
                                    }

                                    HStack(spacing: 12) {
                                        Image(systemName: "lock")
                                            .foregroundStyle(.secondary)
                                            .accessibilityHidden(true)

                                        Group {
                                            if showsPassword {
                                                TextField("Password", text: $password)
                                            } else {
                                                SecureField("Password", text: $password)
                                            }
                                        }
                                        .accessibilityLabel("Password")
                                        .focused($focusedField, equals: .password)
                                        .submitLabel(.go)
                                        .onSubmit(signIn)
                                        .textContentType(.password)
                                        .textInputAutocapitalization(.never)
                                        .foregroundStyle(UfuqTheme.ink)

                                        Button {
                                            showsPassword.toggle()
                                        } label: {
                                            Image(systemName: showsPassword ? "eye.slash" : "eye")
                                                .foregroundStyle(.secondary)
                                                .frame(minWidth: 44, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(showsPassword ? "Hide password" : "Show password")
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: compact ? 48 : 58)
                                    .background(
                                        UfuqTheme.surface,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(fieldBorder(for: .password), lineWidth: 1)
                                    }
                                    .tint(UfuqTheme.action)
                                }

                                if let error = authentication.errorMessage {
                                    Label(error, systemImage: "exclamationmark.circle")
                                        .font(.footnote)
                                        .foregroundStyle(UfuqTheme.destructive)
                                        .fixedSize(horizontal: false, vertical: true)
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
                                        .foregroundStyle(.secondary)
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

                            Spacer(minLength: compact ? 8 : 32)

                            HStack(spacing: 5) {
                                Text("Need access?")
                                    .foregroundStyle(.secondary)
                                Text("Contact your coordinator")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(UfuqTheme.action)
                            }
                            .font(.footnote)
                            .frame(maxWidth: .infinity)
                            .padding(.top, compact ? 4 : 24)
                        }
                        .padding(.horizontal, UfuqTheme.spacing)
                        .padding(.top, 12)
                        .padding(.bottom, UfuqTheme.spacing)
                        .frame(maxWidth: 520, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(minHeight: geometry.size.height, alignment: .top)
                    .foregroundStyle(UfuqTheme.ink)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        contentHeight = height
                    }
                }
                .scrollDisabled(contentHeight <= geometry.size.height + 1)
                .scrollDismissesKeyboard(.interactively)
                .background(alignment: .top) {
                    OrbitHeroView.topColor(for: colorScheme)
                        .frame(height: 1)
                        .ignoresSafeArea(edges: .top)
                }
                .background(UfuqTheme.background.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
            }
        }
        .alert("Enter your email", isPresented: $showsEmailPrompt) {
            Button("OK", role: .cancel) {
                focusedField = .email
            }
        } message: {
            Text("Type your email address above to get a password reset link.")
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
/// when the view is inactive or the keyboard is visible.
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
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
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
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.7)))
            }
        }
    }

    private func orbit(width: CGFloat, height: CGFloat, rotation: Double) -> some View {
        Ellipse().stroke(style: StrokeStyle(lineWidth: 1, dash: [1, 6])).foregroundStyle(Color.white.opacity(0.25))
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
