import SwiftUI
import UfuqModels

struct CLPCompletionView: View {
    let projectTitle: String
    let timeline: JourneyTimeline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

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
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { appeared = true }
        }
    }

    private var celebration: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack {
                Label("CLP · Journey pass", systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                Spacer(minLength: 8)
                Image(systemName: "globe.europe.africa")
                    .font(.title2).foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)
            }
            Text(completed ? "What a journey." : "Your next chapter awaits.")
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(projectTitle).font(.subheadline.weight(.medium))
                .foregroundStyle(UfuqTheme.secondaryText)
            JourneyPlanetarySummary(timeline: timeline)
                .accessibilityHidden(true)
            JourneyTicketDivider()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    completionSummary
                    Spacer(minLength: 0)
                    journeyStamp
                }
                VStack(alignment: .leading, spacing: 16) {
                    completionSummary
                    journeyStamp
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .ufuqGlass(tint: UfuqTheme.action.opacity(0.08))
    }

    private var completionSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Milestones approved").font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)
            Text("\(timeline.approvedCount) / \(timeline.applicableCount)")
                .font(.title2.bold()).monospacedDigit()
            Text(completed ? "Every stage. Every step. Yours." : "Keep going, one stage at a time.")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var journeyStamp: some View {
        Label(completed ? "JOURNEY COMPLETE" : "IN PROGRESS",
              systemImage: completed ? "checkmark.seal.fill" : "paperplane")
            .font(.caption.weight(.heavy))
            .foregroundStyle(completed ? UfuqTheme.success : UfuqTheme.action)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(lineWidth: 2) }
            .padding(4)
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(lineWidth: 1) }
            .rotationEffect(.degrees(reduceMotion ? 0 : -6))
            .scaleEffect(appeared || reduceMotion ? 1 : 0.97)
            .opacity(appeared || reduceMotion ? 1 : 0)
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
