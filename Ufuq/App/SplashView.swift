import SwiftUI

/// Adaptive launch presentation before sign-in.
struct SplashView: View {
    let isRestoring: Bool
    let onContinue: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var started: Date?
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || finished)) { timeline in
            let elapsed = started.map { timeline.date.timeIntervalSince($0) } ?? 0
            presentation(at: reduceMotion || finished ? 2 : elapsed)
        }
        .task {
            started = Date()
            do { try await Task.sleep(for: .seconds(2)) }
            catch { return }
            finished = true
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { onContinue() }
        }
    }

    private func presentation(at time: Double) -> some View {
        ZStack {
            WorkspaceBackground()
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
                OpeningBook(time: time).aspectRatio(1.5, contentMode: .fit)
                    .frame(maxWidth: 240, maxHeight: 160).accessibilityHidden(true)
                Text("UFUQ / أفق").font(.largeTitle.weight(.medium))
                    .splashReveal(time, from: 1.58, to: 1.86)
                Text("Your next horizon.").font(.title3).foregroundStyle(UfuqTheme.secondaryText)
                    .splashReveal(time, from: 1.68, to: 2)
                Spacer()
                Text("BAHRAIN POLYTECHNIC").font(.caption.weight(.medium)).tracking(3)
                    .splashReveal(time, from: 1.68, to: 2)
                Group {
                    if isRestoring {
                        ProgressView().accessibilityLabel("Checking session")
                    }
                }
                .frame(minHeight: 52)
                .padding(.top, UfuqTheme.contentSpacing)
            }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
        }
    }
}

private func progress(_ time: Double, _ start: Double, _ end: Double) -> Double {
    let t = min(1, max(0, (time - start) / (end - start)))
    return t * t * (3 - 2 * t)
}

private extension View {
    func splashReveal(_ time: Double, from start: Double, to end: Double) -> some View {
        let amount = progress(time, start, end)
        return opacity(amount).offset(y: 7 * (1 - amount))
    }
}

private struct OpeningBook: View {
    let time: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let spark = sin(.pi * progress(time, 1.18, 1.59))
            ZStack {
                Ellipse()
                    .fill(UfuqTheme.accent)
                    .blur(radius: 36)
                    .opacity(0.14 * progress(time, 0, 0.5) + 0.15 * spark)
                page(left: true, size: size)
                page(left: false, size: size)
                Image(systemName: "sparkles")
                    .font(.system(size: size.width * 0.17))
                    .foregroundStyle(Color(red: 1, green: 0.88, blue: 0.59))
                    .shadow(color: .orange, radius: 5)
                    .scaleEffect(spark)
                    .opacity(spark)
                    .position(x: size.width * 207 / 288, y: size.height * (scheme == .dark ? 70 : 76) / 192)
            }
        }
    }

    private func page(left: Bool, size: CGSize) -> some View {
        let delay = left ? 0.0 : 0.045
        let fold = pow(1 - min(1, max(0, (time - delay) / 0.5)), 3.0)
        let spine = UnitPoint(x: 0.49, y: 0.61)
        return ZStack {
            if !left && time < 1.22 {
                arrowCover
            }
            Image("UfuqLogo").resizable().scaledToFit()
        }
        .mask(alignment: left ? .leading : .trailing) {
            Rectangle().frame(width: size.width * (left ? 0.49 : 0.51))
        }
        .rotation3DEffect(.degrees((left ? 83 : -83) * fold), axis: (0, 1, 0), anchor: spine, perspective: 0.41)
        .opacity(progress(time, delay, delay + 0.22))
    }

    // The original 288 × 192 artwork has a transparent arrow. Uncover it
    // diagonally from the spine after both pages have finished opening.
    private var arrowCover: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 288, y: size.height / 192)
            let edge = 60 - 180 * progress(time, 0.62, 1.22)
            var mask = Path()
            mask.addLines([CGPoint(x: 0, y: -200), CGPoint(x: 288, y: -200),
                           CGPoint(x: 288, y: 216 + edge), CGPoint(x: 0, y: edge)])
            context.clip(to: mask)
            if scheme == .light { context.translateBy(x: -1, y: 6) }
            var paper = Path()
            paper.addLines([CGPoint(x: 144, y: 115), CGPoint(x: 165, y: 76),
                            CGPoint(x: 212, y: 61), CGPoint(x: 212, y: 120),
                            CGPoint(x: 172, y: 155), CGPoint(x: 144, y: 164)])
            let gold = Gradient(colors: [Color(red: 1, green: 0.73, blue: 0.14),
                                         Color(red: 1, green: 0.85, blue: 0.37)])
            context.fill(paper, with: scheme == .light
                ? .color(Color(red: 0.04, green: 0.14, blue: 0.32))
                : .linearGradient(gold, startPoint: CGPoint(x: 144, y: 164), endPoint: CGPoint(x: 178, y: 61)))
        }
    }
}
