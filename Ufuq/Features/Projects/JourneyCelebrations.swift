import SwiftUI
import UfuqModels

/// Mounted only after the submission service confirms a successful write.
struct SubmissionLaunchCelebration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var launched = false
    @State private var arrived = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if !reduceMotion {
                    Image("LaunchReadyRocket").resizable().scaledToFit()
                        .frame(width: 26, height: 38)
                        .rotationEffect(.degrees(25))
                        .offset(x: launched ? 24 : -8, y: launched ? -58 : 10)
                        .opacity(launched ? 0 : 1)
                }
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2).foregroundStyle(UfuqTheme.success)
                    .opacity(arrived || reduceMotion ? 1 : 0)
            }
            .frame(width: 44, height: 44).clipped().accessibilityHidden(true)
            Text(arrived || reduceMotion ? "Submitted for review." : "Submission sent")
                .font(.headline).foregroundStyle(UfuqTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .ufuqGlass(radius: 20)
        .allowsHitTesting(false)
        .task {
            guard !reduceMotion, scenePhase == .active else {
                arrived = true
                AccessibilityNotification.Announcement("Submitted for review.").post()
                return
            }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            withAnimation(.easeIn(duration: 0.65)) { launched = true }
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            withAnimation(.easeOut(duration: 0.18)) { arrived = true }
            AccessibilityNotification.Announcement("Submitted for review.").post()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { launched = true; arrived = true }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { launched = true; arrived = true }
        }
    }
}

struct FirstStageBoardingRoute: View {
    let node: JourneyTimeline.Node
    var progress: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let start = CGPoint(x: 16, y: 52)
            let end = CGPoint(x: max(48, geometry.size.width - 32), y: 25)
            let route = Path { path in
                path.move(to: start)
                path.addQuadCurve(to: end, control: CGPoint(x: geometry.size.width * 0.5, y: 0))
            }
            route.stroke(UfuqTheme.action.opacity(0.15), style: StrokeStyle(lineWidth: 2, dash: [4, 5]))
            route.trim(from: 0, to: progress)
                .stroke(UfuqTheme.action, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            Image(systemName: "paperplane.fill")
                .font(.title3).foregroundStyle(UfuqTheme.action)
                .position(start)
            JourneyPlanetArtwork(asset: node.planetAsset, showsOrbit: true)
                .frame(width: 48, height: 48)
                .opacity(0.35 + 0.65 * Double(progress))
                .position(end)
        }
        .frame(height: 78)
        .accessibilityHidden(true)
    }
}
