import SwiftUI
import UfuqModels

/// A collection of earned stamps, grouped by the real project that issued each award.
struct HorizonAwardsPassport: View {
    let uid: String
    let awards: [HorizonAward]
    let projectTitles: [String: String]
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedAward: HorizonAward?

    private var projectIDs: [String] {
        awards.reduce(into: []) { ids, award in
            if !ids.contains(award.projectID) { ids.append(award.projectID) }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top),
              count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        LazyVStack(spacing: 20) {
            ForEach(projectIDs, id: \.self) { projectID in
                passportPage(projectID: projectID)
            }
        }
        .sheet(item: $selectedAward) { award in
            NavigationStack {
                ScrollView {
                    VStack(spacing: 20) {
                        HorizonPassportStamp(kind: award.kind, width: 140)
                            .padding(.top, 24)
                        Text(award.kind.title).font(.title2.bold())
                            .multilineTextAlignment(.center)
                        if let title = projectTitles[award.projectID] {
                            Text(title).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        if let date = award.date {
                            Label("Awarded \(date.formatted(date: .abbreviated, time: .omitted))", systemImage: "checkmark.seal")
                                .font(.subheadline).foregroundStyle(UfuqTheme.action)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(24)
                }
                .foregroundStyle(UfuqTheme.ink)
                .background { WorkspaceBackground().ignoresSafeArea() }
                .navigationTitle("Award stamp")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { selectedAward = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func passportPage(projectID: String) -> some View {
        let stamps = awards.filter { $0.projectID == projectID }
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "globe.europe.africa")
                    .font(.title).foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Horizon passport").font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if let title = projectTitles[projectID] {
                        Text(title).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Rectangle().fill(UfuqTheme.action.opacity(0.2)).frame(height: 1)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(stamps) { award in
                    Button { selectedAward = award } label: {
                        stampEntry(award)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Opens award details")
                }
            }
            HStack {
                Text("\(stamps.count) \(stamps.count == 1 ? "stamp" : "stamps") earned")
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(UfuqTheme.secondaryText)
            .padding(.top, 8)
        }
        .padding(16)
        .background(alignment: .bottomTrailing) {
            JourneyPlanetArtwork(asset: "JourneyLaunch", showsOrbit: true)
                .frame(width: 140, height: 140)
                .rotationEffect(.degrees(-18))
                .opacity(0.1)
                .offset(x: 26, y: 32)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .ufuqGlass(radius: 24, tint: UfuqTheme.action.opacity(0.06))
        .overlay {
            RoundedRectangle(cornerRadius: 20).strokeBorder(UfuqTheme.action.opacity(0.16))
                .padding(4).allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private func stampEntry(_ award: HorizonAward) -> some View {
        HStack(alignment: .center, spacing: 10) {
            HorizonPassportStamp(kind: award.kind, width: 58)
                .revealReward("award.\(uid).\(award.id)", haptic: true)
                .padding(.vertical, 6)
            VStack(alignment: .leading, spacing: 8) {
                Text(award.kind.title).font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let date = award.date {
                    Text("Issued \(date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2).foregroundStyle(UfuqTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(UfuqTheme.action.opacity(0.1)).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}

private struct HorizonPassportStamp: View {
    let kind: AchievementKind
    let width: CGFloat

    private var tint: Color {
        kind == .firstProjectCompleted || kind == .milestoneMaster ? UfuqTheme.gold : UfuqTheme.action
    }

    private var tilt: Double {
        switch kind {
        case .industryExperience: -8
        case .firstProjectCompleted: 7
        case .milestoneMaster: -5
        case .researchContributor: 6
        case .teamCollaborator: -7
        }
    }

    var body: some View {
        ZStack {
            PerforatedPostageStamp().fill(
                LinearGradient(colors: [tint.opacity(0.3), tint.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing),
                style: FillStyle(eoFill: true))
            Rectangle().strokeBorder(tint.opacity(0.65), lineWidth: 1)
                .padding(width * 0.12)
            Image(systemName: "sparkle").font(.system(size: width * 0.12))
                .offset(x: -width * 0.22, y: -width * 0.31)
            Image(systemName: "star.fill").font(.system(size: width * 0.08))
                .offset(x: width * 0.24, y: width * 0.3)
            illustration
                .frame(width: width * 0.58, height: width * 0.68)
        }
        .foregroundStyle(tint)
        .frame(width: width, height: width * 1.2)
        .clipped()
        .rotationEffect(.degrees(tilt))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var illustration: some View {
        switch kind {
        case .industryExperience:
            Image("LaunchReadyRocket").resizable().scaledToFit().rotationEffect(.degrees(20))
        case .firstProjectCompleted:
            JourneyPlanetArtwork(asset: "JourneyCheckpoint", showsOrbit: true)
        case .milestoneMaster:
            Image(systemName: "star.circle").resizable().scaledToFit().padding(width * 0.04)
        case .researchContributor:
            ResearchTelescopeArtwork(tint: tint)
        case .teamCollaborator:
            Image(systemName: "globe").resizable().scaledToFit()
        }
    }
}

/// Drawn locally so the research stamp never depends on an unavailable symbol glyph.
private struct ResearchTelescopeArtwork: View {
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            var tripod = Path()
            let pivot = CGPoint(x: w * 0.5, y: h * 0.53)
            for foot in [CGPoint(x: w * 0.19, y: h * 0.93),
                         CGPoint(x: w * 0.5, y: h * 0.96),
                         CGPoint(x: w * 0.81, y: h * 0.93)] {
                tripod.move(to: pivot)
                tripod.addLine(to: foot)
            }
            context.stroke(tripod, with: .color(tint), style: StrokeStyle(lineWidth: max(1.5, w * 0.055), lineCap: .round))
            context.fill(Path(ellipseIn: CGRect(x: w * 0.41, y: h * 0.46, width: w * 0.18, height: w * 0.18)), with: .color(tint))

            var barrel = context
            barrel.translateBy(x: w * 0.5, y: h * 0.34)
            barrel.rotate(by: .degrees(-28))
            let tube = Path(roundedRect: CGRect(x: -w * 0.33, y: -h * 0.1, width: w * 0.66, height: h * 0.2), cornerRadius: w * 0.04)
            barrel.fill(tube, with: .color(tint.opacity(0.35)))
            barrel.stroke(tube, with: .color(tint), lineWidth: max(1.5, w * 0.04))
            for x in [-w * 0.32, w * 0.24] {
                let rim = Path(roundedRect: CGRect(x: x, y: -h * 0.13, width: w * 0.09, height: h * 0.26), cornerRadius: w * 0.025)
                barrel.fill(rim, with: .color(tint))
            }
            let eyepiece = Path(roundedRect: CGRect(x: -w * 0.46, y: -h * 0.04, width: w * 0.13, height: h * 0.08), cornerRadius: w * 0.02)
            barrel.fill(eyepiece, with: .color(tint))
        }
        .accessibilityHidden(true)
    }
}

/// Even-odd cutouts produce real perforations rather than painted-on dots.
private struct PerforatedPostageStamp: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        let radius = rect.width * 0.045
        let horizontalCount = 7
        let verticalCount = 8
        for index in 0...horizontalCount {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(horizontalCount)
            for y in [rect.minY, rect.maxY] {
                path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
        for index in 1..<verticalCount {
            let y = rect.minY + rect.height * CGFloat(index) / CGFloat(verticalCount)
            for x in [rect.minX, rect.maxX] {
                path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
        return path
    }
}
