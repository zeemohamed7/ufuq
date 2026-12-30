import SwiftUI

// Add transparent art with these image-set names to replace the drawings.
// Keep the same 58 × 60 canvas for both dashboard and compact placements.
enum CrewRole: String {
    case student = "CrewStudent"
    case guide = "CrewGuide"
    case control = "CrewMissionControl"

    var suit: LinearGradient {
        LinearGradient(colors: [.white, self == .student ? UfuqTheme.action : accent],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var accent: Color {
        switch self {
        case .student: UfuqTheme.accent
        case .guide: Color(red: 0.05, green: 0.74, blue: 0.69)
        case .control: UfuqTheme.decorativeGold
        }
    }
}

struct UfuqCrew: View {
    let role: CrewRole
    var concerned = false
    var celebrating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = true
    @State private var appeared = Date()

    var body: some View {
        let hasArtwork = UIImage(named: role.rawValue) != nil
        let paused = reduceMotion || scenePhase != .active || !visible
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: paused)) { frame in
            let seconds = paused ? 0 : max(0, frame.date.timeIntervalSince(appeared))
            Group {
                if hasArtwork {
                    Image(role.rawValue).resizable().scaledToFit()
                } else {
                    artwork(seconds)
                }
            }
            .offset(y: -2.5 * sin(seconds * .pi / 2))
            .overlay { if celebrating && !paused { StarBurst() } }
        }
        .frame(width: 58, height: 60)
        .onScrollVisibilityChange { visible = $0 }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func artwork(_ seconds: Double) -> some View {
        let phase = seconds.truncatingRemainder(dividingBy: 6)
        let wave = phase < 1.6 ? sin(phase * .pi * 2.5) * sin(phase * .pi / 1.6) : 0
        SpaceCrew(role: role, wave: concerned ? 0 : celebrating ? sin(seconds * 10) : wave,
                  concerned: concerned)
    }
}

private struct SpaceCrew: View {
    let role: CrewRole
    let wave: Double
    let concerned: Bool

    private var suit: LinearGradient { role.suit }

    var body: some View {
        ZStack {
            ForEach([-1, 1], id: \.self) { side in
                Capsule().fill(suit).frame(width: 9, height: 13)
                    .rotationEffect(.degrees(Double(side) * -18))
                    .offset(x: CGFloat(side) * 7, y: 22)
            }
            Capsule().fill(suit).frame(width: 9, height: 18)
                .rotationEffect(.degrees(30)).offset(x: -14, y: 12)
            Capsule().fill(suit).frame(width: 23, height: 9)
                .rotationEffect(.degrees(-40 + 23 * wave), anchor: .leading)
                .offset(x: 19, y: 14)
            RoundedRectangle(cornerRadius: 7).fill(suit).frame(width: 24, height: 20)
                .overlay {
                    HStack(spacing: 2) {
                        Circle().fill(UfuqTheme.gold).frame(width: 3, height: 3)
                        Capsule().fill(.white).frame(width: 5, height: 2)
                    }
                    .padding(2).background(Color.indigo, in: RoundedRectangle(cornerRadius: 3))
                }
                .offset(y: 12)
            Capsule().fill(role.accent).frame(width: 24, height: 6).offset(y: 6)
            CrewHelmet(role: role, concerned: concerned).offset(y: -10)
            if role != .control {
                Image(systemName: "sparkle").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(UfuqTheme.gold).offset(x: 21, y: -23)
            }
        }
        .rotationEffect(.degrees(-9))
        .frame(width: 58, height: 60)
    }
}

private struct CrewHelmet: View {
    let role: CrewRole
    let concerned: Bool

    var body: some View {
        ZStack {
            if role != .control {
                Capsule().fill(role == .student ? UfuqTheme.action : role.accent)
                    .frame(width: 46, height: 16)
            }
            Ellipse().fill(role.suit).frame(width: 40, height: 36)
            Capsule().fill(LinearGradient(colors: [.indigo, Color(red: 0.09, green: 0.14, blue: 0.26), .black],
                                           startPoint: .topLeading, endPoint: .bottom))
                .frame(width: 33, height: 24)
                .overlay {
                    HStack(spacing: 8) {
                        Capsule().frame(width: 3, height: 6).rotationEffect(.degrees(concerned ? 25 : 0))
                        Capsule().frame(width: 3, height: 6).rotationEffect(.degrees(concerned ? -25 : 0))
                    }
                    .foregroundStyle(.white)
                    Capsule().fill(.white.opacity(0.65)).frame(width: 8, height: 2)
                        .rotationEffect(.degrees(-28)).offset(x: -9, y: -7)
                }
                .offset(y: 1)
            if role == .control { CoordinatorHeadset() }
        }
    }
}

private struct CoordinatorHeadset: View {
    private let gold = CrewRole.control.accent
    private let navy = Color(red: 0.09, green: 0.12, blue: 0.23)

    var body: some View {
        ZStack {
            Ellipse().trim(from: 0.5, to: 1)
                .stroke(gold, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 44, height: 43)
            ForEach([-1, 1], id: \.self) { side in
                RoundedRectangle(cornerRadius: 4)
                    .fill(navy)
                    .frame(width: 9, height: 18)
                    .overlay { Capsule().fill(gold).frame(width: 5, height: 13) }
                    .offset(x: CGFloat(side) * 21, y: 2)
            }
            Path { path in
                path.move(to: CGPoint(x: 2, y: 1))
                path.addQuadCurve(to: CGPoint(x: 18, y: 9), control: CGPoint(x: 3, y: 11))
            }
            .stroke(gold, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .frame(width: 20, height: 12)
            .offset(x: -13, y: 10)
            Capsule().fill(navy).frame(width: 10, height: 6)
                .overlay { Capsule().strokeBorder(gold, lineWidth: 1.5) }
                .offset(x: -4, y: 13)
        }
        .shadow(color: .black.opacity(0.3), radius: 1)
    }
}

#Preview("Character crew") {
    ScrollView {
        HStack(spacing: 26) {
            UfuqCrew(role: .student)
            UfuqCrew(role: .guide)
            UfuqCrew(role: .control)
        }
        .padding(32)
    }
    .background { WorkspaceBackground() }
}
