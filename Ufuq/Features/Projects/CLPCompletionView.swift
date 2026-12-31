import SwiftUI
import UfuqModels

struct CLPCompletionView: View {
    let projectTitle: String
    let timeline: JourneyTimeline
    var projectStatus: ProjectStatus = .active
    private var finalSignOffDecision: PartnerProjectDecision? { timeline.finalSignOffDecision }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var landed = false
    @State private var stampLanded = false
    @Environment(\.scenePhase) private var scenePhase

    private var completed: Bool { timeline.isComplete }
    private var placementStatus: PlacementCompletionStatus {
        PlacementCompletionStatus.evaluate(
            academicComplete: timeline.isAcademicallyComplete,
            hasPartnerFinalSignOff: finalSignOffDecision?.kind == .finalSignOff,
            projectStatus: projectStatus
        )
    }
    private var stages: [JourneyTimeline.Node] { timeline.nodes.filter { $0.milestone != nil } }

    var body: some View {
        WorkspacePage(title: "CLP Completion") {
            celebration
            partnerClosureCard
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
        .overlay {
            if placementStatus == .placementComplete { JourneyStarConfetti() }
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
        .task(id: completed) {
            guard completed, !stampLanded else { return }
            guard !reduceMotion, scenePhase == .active else { stampLanded = true; return }
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.64)) { stampLanded = true }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { stampLanded = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stampLanded = true }
        }
    }

    private var landing: some View {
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
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
        .accessibilityHidden(true)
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
            Text(headlineTitle)
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(projectTitle).font(.subheadline.weight(.medium))
                .foregroundStyle(UfuqTheme.secondaryText)
            if completed {
                landing
            } else {
                JourneyPlanetarySummary(timeline: timeline)
                    .accessibilityHidden(true)
            }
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

    private var headlineTitle: String {
        switch placementStatus {
        case .placementComplete: "Placement complete."
        case .signedOffAwaitingProjectClosure: "Final delivery signed off."
        case .academicallyCompleteAwaitingSignOff: "Academic milestones complete."
        case .inProgress: "Your next chapter awaits."
        }
    }

    private var completionSubtitle: String {
        switch placementStatus {
        case .placementComplete:
            "All academic milestones approved, partner signed off, and project closed."
        case .signedOffAwaitingProjectClosure:
            "Your academic milestones and partner sign-off are complete. The shared project will close once all teammates finish."
        case .academicallyCompleteAwaitingSignOff:
            "All academic milestones are approved. Awaiting industry partner final sign-off."
        case .inProgress:
            "Keep going, one stage at a time."
        }
    }

    private var stampTitle: String {
        switch placementStatus {
        case .placementComplete: "PLACEMENT COMPLETE"
        case .signedOffAwaitingProjectClosure: "SIGNED OFF"
        case .academicallyCompleteAwaitingSignOff: "ACADEMIC COMPLETE"
        case .inProgress: "IN PROGRESS"
        }
    }

    private var stampColor: Color {
        switch placementStatus {
        case .placementComplete, .signedOffAwaitingProjectClosure: UfuqTheme.success
        case .academicallyCompleteAwaitingSignOff: UfuqTheme.gold
        case .inProgress: UfuqTheme.action
        }
    }

    @ViewBuilder
    private var partnerClosureCard: some View {
        UfuqGlassCard {
            HStack(spacing: 8) {
                Label("Industry partner final sign-off", systemImage: "building.2")
                    .font(.headline)
                Spacer(minLength: 0)
                Text(projectStatus.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(projectStatus == .completed ? UfuqTheme.success : UfuqTheme.action)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        (projectStatus == .completed ? UfuqTheme.success : UfuqTheme.action).opacity(0.14),
                        in: Capsule()
                    )
            }
            if let decision = finalSignOffDecision, decision.kind == .finalSignOff {
                Label("Signed off by \(decision.partnerName)", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.success)
                Text(decision.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
                if !decision.feedback.isEmpty {
                    Text(decision.feedback)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.ink)
                }
            } else {
                Text("Awaiting industry partner final sign-off on Demo & viva voce.")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }

    private var completionSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Milestones approved").font(.caption)
                .foregroundStyle(UfuqTheme.secondaryText)
            Text("\(timeline.approvedCount) / \(timeline.applicableCount)")
                .font(.title2.bold()).monospacedDigit()
            Text(completionSubtitle)
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var journeyStamp: some View {
        Label(stampTitle,
              systemImage: completed ? "checkmark.seal.fill" : "paperplane")
            .font(.caption.weight(.heavy))
            .foregroundStyle(stampColor)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(lineWidth: 2) }
            .padding(4)
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(lineWidth: 1) }
            .rotationEffect(.degrees(reduceMotion ? 0 : completed && !stampLanded ? -14 : -6))
            .scaleEffect(reduceMotion || !completed || stampLanded ? 1 : 1.18)
            .offset(y: reduceMotion || !completed || stampLanded ? 0 : -12)
            .opacity(reduceMotion || (completed ? stampLanded : appeared) ? 1 : 0)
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


private struct JourneyStarConfetti: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var falling = false
    @State private var finished = false

    var body: some View {
        GeometryReader { geometry in
            if !finished, !reduceMotion, scenePhase == .active {
                ForEach(0..<28, id: \.self) { index in
                    let fraction = CGFloat((index * 37 + 13) % 100) / 100
                    let delay = Double(index % 7) * 0.08
                    Image(systemName: index.isMultiple(of: 3) ? "sparkle" : "star.fill")
                        .font(.system(size: CGFloat(8 + index % 7)))
                        .foregroundStyle(index.isMultiple(of: 3) ? UfuqTheme.gold : UfuqTheme.action)
                        .rotationEffect(.degrees(falling ? Double(index * 31 + 140) : Double(index * 13)))
                        .position(x: geometry.size.width * fraction,
                                  y: falling ? geometry.size.height + 24 : -24 - CGFloat(index % 5) * 18)
                        .offset(x: falling ? CGFloat(index.isMultiple(of: 2) ? 24 : -24) : 0)
                        .opacity(falling ? 0 : 0.95)
                        .animation(.easeIn(duration: 2.8 + Double(index % 4) * 0.2).delay(delay), value: falling)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            falling = true
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            finished = true
        }
    }
}
