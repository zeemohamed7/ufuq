import SwiftUI

extension View {
    func animateRows<Value: Equatable>(_ ids: Value) -> some View {
        modifier(RowMotion(ids: ids))
    }

    func revealReward(_ key: String?, haptic: Bool = false) -> some View {
        modifier(RewardReveal(key: key, haptic: haptic))
    }

    func validationShake(_ error: String?) -> some View {
        modifier(ValidationShake(error: error))
    }
}

private struct RowMotion<Value: Equatable>: ViewModifier {
    let ids: Value
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        content.animation(reduced ? nil : .snappy(duration: 0.32), value: ids)
    }
}

private struct ValidationShake: ViewModifier {
    let error: String?
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        let shake = !reduced && error != nil
        content.keyframeAnimator(initialValue: CGFloat.zero, trigger: shake) { view, x in
            view.offset(x: shake ? x : 0)
        } keyframes: { _ in
            LinearKeyframe(-4, duration: 0.06)
            LinearKeyframe(4, duration: 0.08)
            LinearKeyframe(-2, duration: 0.07)
            LinearKeyframe(0, duration: 0.06)
        }
    }
}

// Only presentation history is local. Verification and award eligibility stay server-driven.
private struct RewardReveal: ViewModifier {
    let key: String?
    let haptic: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var revealed = false
    @State private var visible = false

    func body(content: Content) -> some View {
        let motionEnabled = !reduced
        content
            .keyframeAnimator(initialValue: 1.0, trigger: revealed) { view, scale in
                view.scaleEffect(motionEnabled ? scale : 1)
                    .saturation(motionEnabled ? max(0, 1 - (scale - 1) * 5) : 1)
            } keyframes: { _ in
                LinearKeyframe(1.17, duration: 0.14)
                SpringKeyframe(1, duration: 0.35)
            }
            .overlay { if revealed && !reduced { StarBurst() } }
            .sensoryFeedback(.success, trigger: revealed) { _, new in new && haptic }
            .onScrollVisibilityChange { visible = $0 }
            .task(id: visible ? key : nil) {
                guard visible, let key, !Task.isCancelled else { return }
                let record = "ufuq.revealed." + key
                guard !UserDefaults.standard.bool(forKey: record) else { return }
                UserDefaults.standard.set(true, forKey: record)
                revealed = true
            }
    }
}

struct StarBurst: View {
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        ZStack {
            ForEach(0..<7) { i in
                let angle = Double(i) * 2 * .pi / 7
                let radius: Double = expanded ? 38 : 10
                Image(systemName: "sparkle")
                    .font(.caption2)
                    .foregroundStyle(i.isMultiple(of: 2) ? UfuqTheme.gold : UfuqTheme.action)
                    .offset(x: radius * cos(angle), y: radius * sin(angle))
                    .opacity(expanded || reduced ? 0 : 1)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { withAnimation(reduced ? nil : .easeOut(duration: 0.9)) { expanded = true } }
    }
}

nonisolated struct RisingCount: View, Animatable {
    private var number: Double
    var animatableData: Double {
        get { number }
        set { number = newValue }
    }
    init(_ value: Int) { number = Double(value) }
    var body: some View { Text(String(Int(number.rounded()))).monospacedDigit() }
}

struct OrbitSky: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduced || phase != .active)) { frame in
            Canvas { context, size in
                let t = reduced ? 0 : frame.date.timeIntervalSinceReferenceDate
                for i in 0..<32 {
                    let x = (Double(i) * 0.618 + 0.014 * sin(t / 5 + Double(i))).truncatingRemainder(dividingBy: 1)
                    let y = Double(i * 37 % 101) / 101
                    let dot = CGRect(x: x * size.width, y: y * size.height, width: 2, height: 2)
                    context.fill(Path(ellipseIn: dot), with: .color(UfuqTheme.action.opacity(0.22)))
                }
                let flight = t.truncatingRemainder(dividingBy: 21)
                if !reduced && flight < 1 {
                    let end = CGPoint(x: (1.15 - flight * 1.4) * size.width, y: 25 + flight * 125)
                    let start = CGPoint(x: end.x + 56, y: end.y - 14)
                    var trail = Path()
                    trail.move(to: start)
                    trail.addLine(to: end)
                    context.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, UfuqTheme.action.opacity(0.55)]),
                                                                 startPoint: start, endPoint: end), lineWidth: 1.5)
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct DrawnCheck: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var drawn = false
    var body: some View {
        Circle().fill(UfuqTheme.success)
            .overlay {
                Path { path in
                    path.move(to: CGPoint(x: 5, y: 10))
                    path.addLine(to: CGPoint(x: 9, y: 14))
                    path.addLine(to: CGPoint(x: 16, y: 6))
                }
                .trim(from: 0, to: drawn || reduced ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 21, height: 21)
            .accessibilityHidden(true)
            .onAppear { withAnimation(reduced ? nil : .easeOut(duration: 0.4)) { drawn = true } }
    }
}

struct UrgentGlow: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var visible = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08, paused: reduced || !visible || phase != .active)) { frame in
            Circle().fill(tint).blur(radius: 8)
                .opacity(reduced ? 0 : 0.19 + 0.1 * sin(frame.date.timeIntervalSinceReferenceDate * 2))
        }
        .onScrollVisibilityChange { visible = $0 }
    }
}

struct LightSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var moved = false

    var body: some View {
        GeometryReader { size in
            if !reduced {
                LinearGradient(colors: [.clear, .white.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: size.size.width * 0.4)
                    .offset(x: size.size.width * (moved ? 1 : -0.4))
                    .onAppear { withAnimation(.easeInOut(duration: 1.25)) { moved = true } }
            }
        }
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}
