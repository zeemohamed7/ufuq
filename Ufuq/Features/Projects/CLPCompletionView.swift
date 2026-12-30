import SwiftUI
import UfuqModels

struct CLPCompletionView: View {
    let projectTitle: String
    let timeline: JourneyTimeline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var landed = false

    private var completed: Bool { timeline.isComplete }
    private var stages: [JourneyTimeline.Node] { timeline.nodes.filter { $0.milestone != nil } }

    var body: some View {
        WorkspacePage(title: "CLP Completion") {
            celebration
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Your journey").font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(timeline.approvedCount)/\(timeline.applicableCount)")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(UfuqTheme.action)
                }
                VStack(spacing: 0) {
                    ForEach(Array(stages.enumerated()), id: \.element.id) { index, node in
                        milestoneRow(node, index: index)
                    }
                }
            }
            .padding(16)
            .ufuqGlass()
        }
        .onAppear {
            if completed, let first = timeline.milestones.first {
                let key = "ufuq.landing.\(first.studentID).\(first.projectID)"
                let seen = UserDefaults.standard.bool(forKey: key)
                UserDefaults.standard.set(true, forKey: key)
                withAnimation(reduceMotion || seen ? nil : .spring(duration: 1.1)) { landed = true }
            }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { appeared = true }
        }
    }

    private var celebration: some View {
        VStack(spacing: UfuqTheme.contentSpacing) {
            ZStack {
                Circle().fill(UfuqTheme.action.opacity(0.08))
                    .frame(width: 132, height: 132)
                JourneyPlanetArtwork(asset: "JourneyLanding", showsOrbit: true)
                    .frame(width: 148, height: 148)
                Image(systemName: "sparkle")
                    .font(.title3).foregroundStyle(UfuqTheme.action)
                    .offset(x: -76, y: -36)
                Image(systemName: "sparkle")
                    .font(.caption).foregroundStyle(UfuqTheme.action)
                    .offset(x: 78, y: 26)
                if completed {
                    UfuqCrew(role: .student)
                        .offset(x: -49, y: landed || reduceMotion ? -33 : -96)
                    HStack(spacing: 0) {
                        Rectangle().frame(width: 2, height: 40)
                        Text("Ufuq").font(.caption2.bold()).padding(4)
                            .foregroundStyle(UfuqTheme.onAction).background(UfuqTheme.action)
                            .offset(y: -10)
                    }
                    .scaleEffect(y: landed || reduceMotion ? 1 : 0, anchor: .bottom)
                    .offset(x: -9, y: -39)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title).foregroundStyle(UfuqTheme.success)
                        .padding(8)
                        .background(UfuqTheme.surface, in: Circle())
                        .offset(x: 48, y: 46)
                }
            }
            .frame(height: 156)
            .accessibilityHidden(true)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.97)
            VStack(spacing: UfuqTheme.compactSpacing) {
                Text(completed ? "You made it!" : "Your CLP journey")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                Text(completed ? "Journey complete" : "Keep exploring")
                    .font(.title.bold()).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(projectTitle).font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center).foregroundStyle(UfuqTheme.secondaryText)
            }
            Label("\(timeline.approvedCount) of \(timeline.applicableCount) milestones approved",
                  systemImage: completed ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                .font(.caption.weight(.semibold))
                .foregroundStyle(completed ? UfuqTheme.success : UfuqTheme.action)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(UfuqTheme.action.opacity(0.08), in: Capsule())
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(UfuqTheme.spacing)
        .ufuqGlass(tint: UfuqTheme.action.opacity(0.08))
    }

    private func milestoneRow(_ node: JourneyTimeline.Node, index: Int) -> some View {
        let topPadding: CGFloat = index == 0 ? 4 : UfuqTheme.compactSpacing
        let bottomPadding: CGFloat = index == stages.count - 1 ? 4 : UfuqTheme.compactSpacing
        return HStack(spacing: UfuqTheme.contentSpacing) {
            JourneyPlanetArtwork(asset: node.planetAsset, phase: Double(index))
                .frame(width: 48, height: 48)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(node.title ?? node.stage.workspaceTitle)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let milestone = node.milestone {
                    Text(milestone.status == .approved ? "Approved by supervisor" : milestone.status.workspaceTitle)
                        .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: node.milestone?.status == .approved ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(node.milestone?.status == .approved ? UfuqTheme.success : UfuqTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            // Each segment meets the next row, even when text wraps.
            if stages.count > 1 {
                GeometryReader { geometry in
                    Rectangle().fill(UfuqTheme.action.opacity(0.18))
                        .frame(width: 1)
                        .padding(.top, index == 0 ? (geometry.size.height + topPadding - bottomPadding) / 2 : 0)
                        .padding(.bottom, index == stages.count - 1 ? (geometry.size.height + bottomPadding - topPadding) / 2 : 0)
                        .offset(x: 28)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
