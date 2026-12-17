import SwiftUI

/// Adaptive launch presentation before sign-in.
struct SplashView: View {
    let isRestoring: Bool
    let onContinue: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            UfuqTheme.background.ignoresSafeArea()
            GeometryReader { geometry in
                Ellipse()
                    .fill(UfuqTheme.accent.opacity(0.12))
                    .blur(radius: 55)
                    .frame(width: geometry.size.width * 1.4, height: 300)
                    .position(x: geometry.size.width / 2, y: geometry.size.height * 0.7)
                Ellipse()
                    .stroke(UfuqTheme.accent.opacity(0.22), lineWidth: 1)
                    .frame(width: geometry.size.width * 1.5, height: 240)
                    .position(x: geometry.size.width / 2, y: geometry.size.height * 0.87)
            }.clipped().accessibilityHidden(true)
            VStack(spacing: UfuqTheme.spacing) {
                Spacer()
                Image("UfuqLogo").resizable().scaledToFit()
                    .frame(maxWidth: 240, maxHeight: 160).accessibilityHidden(true)
                Text("UFUQ / أفق").font(.largeTitle.weight(.medium))
                Text("Your next horizon.").font(.title3).foregroundStyle(.secondary)
                Spacer()
                Text("BAHRAIN POLYTECHNIC").font(.caption.weight(.medium)).tracking(3)
                Group {
                    if isRestoring {
                        ProgressView().accessibilityLabel("Checking session")
                    } else {
                        Button("Continue", action: onContinue)
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                }
                .frame(minHeight: 52)
                .padding(.top, UfuqTheme.contentSpacing)
            }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
        }
        .task {
            do { try await Task.sleep(for: .seconds(2)) }
            catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { onContinue() }
        }
    }
}
