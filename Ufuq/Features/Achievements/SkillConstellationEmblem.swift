import SwiftUI
import UfuqModels

/// Custom geometric constellation diagrams matching the eight Figma employability skill emblems.
struct SkillConstellationEmblem: View {
    let skill: SkillCluster
    var size: CGFloat = 46
    /// Twenty discrete reveal steps; existing uses remain fully drawn.
    var revealStep = 20
    @Environment(\.colorScheme) private var colorScheme

    private var solidFill: Color {
        colorScheme == .dark ? Color(red: 184 / 255, green: 158 / 255, blue: 1) : UfuqTheme.ink
    }

    private var lineColor: Color {
        solidFill.opacity(colorScheme == .dark ? 0.55 : 0.48)
    }

    private var nodeStrokeColor: Color {
        solidFill.opacity(colorScheme == .dark ? 0.78 : 0.72)
    }

    var body: some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height)
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            switch skill {
            case .communication:
                drawCommunication(in: &context, center: center, size: s)
            case .teamwork:
                drawTeamwork(in: &context, center: center, size: s)
            case .problemSolving:
                drawProblemSolving(in: &context, center: center, size: s)
            case .planningAndOrganization:
                drawPlanningAndOrganization(in: &context, center: center, size: s)
            case .learning:
                drawLearning(in: &context, center: center, size: s)
            case .initiativeAndEnterprise:
                drawInitiative(in: &context, center: center, size: s)
            case .selfManagement:
                drawSelfManagement(in: &context, center: center, size: s)
            case .technology:
                drawTechnology(in: &context, center: center, size: s)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func point(center: CGPoint, angleDegrees: Double, radius: CGFloat) -> CGPoint {
        let radians = angleDegrees * .pi / 180
        return CGPoint(
            x: center.x + cos(radians) * radius,
            y: center.y + sin(radians) * radius
        )
    }

    private func drawCommunication(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let rays: [(angle: Double, length: CGFloat, endDot: Bool, filled: Bool)] = [
            (-90, 0.40, true, false),
            (-64, 0.31, true, false),
            (-38, 0.43, true, false),
            (-12, 0.36, true, true),
            (15, 0.44, true, false),
            (42, 0.32, true, false),
            (68, 0.39, true, true),
            (96, 0.34, true, false),
            (126, 0.46, true, false), // Longer tail-left ray seen in Figma
            (154, 0.33, true, false),
            (182, 0.41, true, false),
            (212, 0.35, true, true),
            (242, 0.39, true, false)
        ]
        for ray in rays.prefix(revealStep) {
            let end = point(center: center, angleDegrees: ray.angle, radius: s * ray.length)
            var path = Path()
            path.move(to: center)
            path.addLine(to: end)
            context.stroke(path, with: .color(lineColor), lineWidth: max(0.8, s * 0.018))

            let nodeRadius = s * (ray.filled ? 0.032 : 0.038)
            let circle = Path(ellipseIn: CGRect(
                x: end.x - nodeRadius,
                y: end.y - nodeRadius,
                width: nodeRadius * 2,
                height: nodeRadius * 2
            ))
            if ray.filled {
                context.fill(circle, with: .color(solidFill))
            } else {
                context.fill(circle, with: .color(UfuqTheme.surface))
                context.stroke(circle, with: .color(nodeStrokeColor), lineWidth: max(0.9, s * 0.02))
            }
        }
        let hubR = s * 0.105
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)),
            with: .color(solidFill)
        )
    }

    private func drawTeamwork(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let outerR = s * 0.41
        let nodes = (0..<min(8, revealStep)).map { index in
            point(center: center, angleDegrees: Double(index) * 45 - 90, radius: outerR)
        }
        for i in nodes.indices {
            for j in (i + 1)..<nodes.count {
                var chord = Path()
                chord.move(to: nodes[i])
                chord.addLine(to: nodes[j])
                context.stroke(chord, with: .color(lineColor.opacity(0.65)), lineWidth: max(0.75, s * 0.016))
            }
        }
        let nodeR = s * 0.044
        for node in nodes {
            let circle = Path(ellipseIn: CGRect(x: node.x - nodeR, y: node.y - nodeR, width: nodeR * 2, height: nodeR * 2))
            context.fill(circle, with: .color(UfuqTheme.surface))
            context.stroke(circle, with: .color(nodeStrokeColor), lineWidth: max(1.0, s * 0.022))
        }
        let hubR = s * 0.155
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)),
            with: .color(solidFill)
        )
    }

    private func drawProblemSolving(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let ringRadii: [CGFloat] = [0.22, 0.27, 0.32, 0.37, 0.42]
        let gapAngles: [Double] = [30, 145, 260, 85, 210]
        for (idx, fraction) in ringRadii.prefix(revealStep).enumerated() {
            let r = s * fraction
            let gap = gapAngles[idx % gapAngles.count]
            var arc1 = Path()
            arc1.addArc(
                center: center,
                radius: r,
                startAngle: .degrees(gap + 14),
                endAngle: .degrees(gap + 165),
                clockwise: false
            )
            var arc2 = Path()
            arc2.addArc(
                center: center,
                radius: r,
                startAngle: .degrees(gap + 190),
                endAngle: .degrees(gap + 345),
                clockwise: false
            )
            context.stroke(arc1, with: .color(nodeStrokeColor), lineWidth: max(1.0, s * 0.024))
            context.stroke(arc2, with: .color(nodeStrokeColor), lineWidth: max(1.0, s * 0.024))
        }
        let hubR = s * 0.145
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)),
            with: .color(solidFill)
        )
    }

    private func drawPlanningAndOrganization(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let columns = 4
        let rows = 5
        let colSpacing = s * 0.21
        let startX = center.x - colSpacing * 1.5
        let rowCenters: [CGFloat] = [0.80, 0.62, 0.45, 0.30, 0.18].map { center.y - s * 0.5 + s * $0 }
        let rowRadii: [CGFloat] = [0.072, 0.058, 0.045, 0.033, 0.022].map { s * $0 }

        for col in 0..<columns {
            let x = startX + CGFloat(col) * colSpacing
            for row in 0..<rows {
                guard col * rows + row < revealStep else { continue }
                let y = rowCenters[row]
                let r = rowRadii[row]
                let circle = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                if col == 1 && row == 1 {
                    context.fill(circle, with: .color(solidFill))
                } else {
                    let opacity = 1.0 - Double(row) * 0.14
                    context.stroke(circle, with: .color(nodeStrokeColor.opacity(opacity)), lineWidth: max(1.0, s * 0.024))
                }
            }
        }
    }

    private func drawLearning(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let spokeCount = 8
        for i in 0..<min(spokeCount, revealStep) {
            let angle = Double(i) * (360.0 / Double(spokeCount)) - 90
            let innerCenter = point(center: center, angleDegrees: angle, radius: s * 0.23)
            let outerCenter = point(center: center, angleDegrees: angle, radius: s * 0.39)

            var ray = Path()
            ray.move(to: center)
            ray.addLine(to: outerCenter)
            context.stroke(ray, with: .color(lineColor.opacity(0.6)), lineWidth: max(0.75, s * 0.016))

            let innerR = s * 0.032
            let innerCircle = Path(ellipseIn: CGRect(x: innerCenter.x - innerR, y: innerCenter.y - innerR, width: innerR * 2, height: innerR * 2))
            context.fill(innerCircle, with: .color(UfuqTheme.surface))
            context.stroke(innerCircle, with: .color(nodeStrokeColor), lineWidth: max(0.9, s * 0.02))

            let outerR = s * 0.056
            let outerCircle = Path(ellipseIn: CGRect(x: outerCenter.x - outerR, y: outerCenter.y - outerR, width: outerR * 2, height: outerR * 2))
            context.fill(outerCircle, with: .color(UfuqTheme.surface))
            context.stroke(outerCircle, with: .color(nodeStrokeColor), lineWidth: max(1.0, s * 0.022))
        }
        let hubR = s * 0.11
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)),
            with: .color(solidFill)
        )
    }

    private func drawInitiative(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let arcs: [(dx: CGFloat, dy: CGFloat, r: CGFloat, start: Double, end: Double, width: CGFloat)] = [
            (-0.18, 0.12, 0.19, 100, 325, 0.06),
            (0.05, -0.05, 0.21, 200, 40, 0.065),
            (0.21, 0.08, 0.15, 290, 145, 0.05),
            (-0.02, 0.20, 0.12, 160, 30, 0.045)
        ]
        for arc in arcs.prefix(revealStep) {
            let c = CGPoint(x: center.x + s * arc.dx, y: center.y + s * arc.dy)
            var path = Path()
            path.addArc(center: c, radius: s * arc.r, startAngle: .degrees(arc.start), endAngle: .degrees(arc.end), clockwise: false)
            context.stroke(path, with: .color(solidFill.opacity(0.82)), style: StrokeStyle(lineWidth: s * arc.width, lineCap: .round))
        }
        let solidNodes: [(CGFloat, CGFloat, CGFloat)] = [
            (-0.20, 0.12, 0.075),
            (0.04, -0.05, 0.062),
            (0.22, -0.15, 0.048)
        ]
        for (dx, dy, r) in solidNodes.prefix(max(0, revealStep - arcs.count)) {
            let pt = CGPoint(x: center.x + s * dx, y: center.y + s * dy)
            let radius = s * r
            context.fill(Path(ellipseIn: CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)), with: .color(solidFill))
        }
        let ringPt = CGPoint(x: center.x + s * 0.19, y: center.y + s * 0.12)
        let ringR = s * 0.045
        if revealStep >= 8 {
            context.stroke(Path(ellipseIn: CGRect(x: ringPt.x - ringR, y: ringPt.y - ringR, width: ringR * 2, height: ringR * 2)), with: .color(nodeStrokeColor), lineWidth: max(1.0, s * 0.025))
        }
    }

    private func drawSelfManagement(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let r = s * 0.40
        let outerRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: outerRect), with: .color(UfuqTheme.surface))

        let filledQuadrants: [(Double, Double)] = [(180, 270), (0, 90)]
        for (start, end) in filledQuadrants.prefix(revealStep) {
            var wedge = Path()
            wedge.move(to: center)
            wedge.addArc(center: center, radius: r, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
            wedge.closeSubpath()
            context.fill(wedge, with: .color(solidFill))
        }
        context.stroke(Path(ellipseIn: outerRect), with: .color(solidFill), lineWidth: max(1.2, s * 0.03))

        let dotOffset = r * 0.50
        let dotR = s * 0.045
        let dots: [(angle: Double, isLight: Bool)] = [
            (225, true),
            (45, true),
            (315, false),
            (135, false)
        ]
        for dot in dots.prefix(max(0, revealStep - filledQuadrants.count)) {
            let p = point(center: center, angleDegrees: dot.angle, radius: dotOffset)
            let rect = CGRect(x: p.x - dotR, y: p.y - dotR, width: dotR * 2, height: dotR * 2)
            context.fill(Path(ellipseIn: rect), with: .color(dot.isLight ? UfuqTheme.surface : solidFill))
        }
    }

    private func drawTechnology(in context: inout GraphicsContext, center: CGPoint, size s: CGFloat) {
        let tracks: [(x: CGFloat, topY: CGFloat, bottomY: CGFloat, filledTop: Bool)] = [
            (-0.28, -0.18, 0.24, false),
            (-0.10, -0.34, 0.30, true),
            (0.08, -0.24, 0.34, false),
            (0.26, -0.32, 0.18, true)
        ]
        for track in tracks.prefix(revealStep) {
            let x = center.x + s * track.x
            let top = CGPoint(x: x, y: center.y + s * track.topY)
            let bottom = CGPoint(x: x, y: center.y + s * track.bottomY)
            var line = Path()
            line.move(to: top)
            line.addLine(to: bottom)
            context.stroke(line, with: .color(lineColor), lineWidth: max(1.0, s * 0.025))

            let r = s * 0.05
            let topCircle = Path(ellipseIn: CGRect(x: top.x - r, y: top.y - r, width: r * 2, height: r * 2))
            if track.filledTop {
                context.fill(topCircle, with: .color(solidFill))
            } else {
                context.fill(topCircle, with: .color(UfuqTheme.surface))
                context.stroke(topCircle, with: .color(nodeStrokeColor), lineWidth: max(1.0, s * 0.024))
            }

            let bottomR = s * 0.038
            let bottomCircle = Path(ellipseIn: CGRect(x: bottom.x - bottomR, y: bottom.y - bottomR, width: bottomR * 2, height: bottomR * 2))
            context.fill(bottomCircle, with: .color(track.filledTop ? UfuqTheme.surface : solidFill))
            if track.filledTop {
                context.stroke(bottomCircle, with: .color(nodeStrokeColor), lineWidth: max(0.9, s * 0.02))
            }
        }
        var bridge = Path()
        bridge.move(to: CGPoint(x: center.x - s * 0.28, y: center.y + s * 0.04))
        bridge.addLine(to: CGPoint(x: center.x + s * 0.08, y: center.y + s * 0.04))
        if revealStep >= tracks.count {
            context.stroke(bridge, with: .color(lineColor), lineWidth: max(1.0, s * 0.022))
        }
    }
}
