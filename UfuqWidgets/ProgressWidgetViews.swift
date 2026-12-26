import SwiftUI
import UfuqModels
import WidgetKit

struct ProgressWidgetEntryView: View {
    let entry: ProgressWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = WidgetPalette(colorScheme: colorScheme)
        Group {
            switch family {
            case .systemMedium:
                MediumProgressWidgetView(snapshot: entry.snapshot, palette: palette)
            default:
                SmallProgressWidgetView(snapshot: entry.snapshot, palette: palette)
            }
        }
        .containerBackground(for: .widget) {
            palette.background
        }
    }
}

private struct WidgetPalette {
    let colorScheme: ColorScheme

    var background: Color {
        colorScheme == .dark
            ? Color(red: 13 / 255, green: 17 / 255, blue: 32 / 255)
            : Color.white
    }

    var ink: Color {
        colorScheme == .dark
            ? Color(red: 241 / 255, green: 244 / 255, blue: 255 / 255)
            : Color(red: 23 / 255, green: 36 / 255, blue: 66 / 255)
    }

    var muted: Color {
        colorScheme == .dark
            ? Color(red: 169 / 255, green: 180 / 255, blue: 204 / 255)
            : Color(red: 88 / 255, green: 99 / 255, blue: 124 / 255)
    }

    var track: Color {
        colorScheme == .dark
            ? Color(red: 46 / 255, green: 51 / 255, blue: 82 / 255)
            : ink.opacity(0.14)
    }

    var activeArcGradient: LinearGradient {
        if colorScheme == .dark {
            LinearGradient(
                colors: [
                    Color(red: 145 / 255, green: 109 / 255, blue: 1.0),
                    Color(red: 182 / 255, green: 156 / 255, blue: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        } else {
            LinearGradient(
                colors: [
                    Color(red: 102 / 255, green: 53 / 255, blue: 181 / 255),
                    Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    var gold: Color {
        Color(red: 243 / 255, green: 201 / 255, blue: 105 / 255)
    }

    var secondaryButtonFill: Color {
        colorScheme == .dark
            ? Color(red: 20 / 255, green: 26 / 255, blue: 46 / 255)
            : Color(red: 245 / 255, green: 243 / 255, blue: 239 / 255)
    }

    var secondaryButtonBorder: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.16)
            : ink.opacity(0.14)
    }

    var primaryButtonFill: Color {
        colorScheme == .dark
            ? Color(red: 182 / 255, green: 156 / 255, blue: 1.0)
            : Color(red: 102 / 255, green: 53 / 255, blue: 181 / 255)
    }

    var primaryButtonText: Color {
        colorScheme == .dark
            ? Color(red: 13 / 255, green: 17 / 255, blue: 32 / 255)
            : Color.white
    }
}

private struct SmallProgressWidgetView: View {
    let snapshot: ProgressWidgetSnapshot
    let palette: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                WidgetBrandMark()
                Spacer(minLength: 4)
                if snapshot.status == .active {
                    Text(snapshot.fractionText)
                        .font(.system(size: 22, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .widgetAccentable()
                }
            }

            Spacer(minLength: 6)

            Text(snapshot.projectTitle)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 6)

            if snapshot.status == .active {
                OrbitalProgressArc(
                    progress: snapshot.progressFraction,
                    palette: palette
                )
                .frame(height: 36)
                .accessibilityHidden(true)
            } else {
                Text(snapshot.mediumSubtitleText)
                    .font(.caption)
                    .foregroundStyle(palette.muted)
                    .lineLimit(3)
                    .minimumScaleFactor(0.9)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 6)

            Text(snapshot.smallFooterText)
                .font(.caption)
                .foregroundStyle(palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(snapshot.viewProgressURL)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        guard snapshot.status == .active else {
            return "\(snapshot.projectTitle). \(snapshot.smallFooterText)."
        }
        return "\(snapshot.projectTitle), \(snapshot.approvedCount) of \(snapshot.totalCount) milestones approved. \(snapshot.smallFooterText)."
    }
}

private struct MediumProgressWidgetView: View {
    let snapshot: ProgressWidgetSnapshot
    let palette: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                WidgetBrandMark()
                Spacer(minLength: 8)
                if snapshot.status == .active {
                    Text(snapshot.fractionText)
                        .font(.system(size: 24, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .widgetAccentable()
                }
            }

            Spacer(minLength: 6)

            VStack(alignment: .leading, spacing: 3) {
                Text(snapshot.projectTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(snapshot.mediumSubtitleText)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 10)

            actionRow
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var actionRow: some View {
        if snapshot.status == .active {
            HStack(spacing: 10) {
                Link(destination: snapshot.viewProgressURL) {
                    Text("View progress")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(palette.secondaryButtonFill, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(palette.secondaryButtonBorder, lineWidth: 1)
                        }
                }
                .accessibilityLabel("View progress for \(snapshot.projectTitle)")

                Link(destination: snapshot.addUpdateURL) {
                    Text(snapshot.canAddUpdate ? "Add update" : "View milestone")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(snapshot.canAddUpdate ? palette.primaryButtonText : palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(
                            snapshot.canAddUpdate ? palette.primaryButtonFill : palette.secondaryButtonFill,
                            in: Capsule()
                        )
                        .overlay {
                            if !snapshot.canAddUpdate {
                                Capsule().strokeBorder(palette.secondaryButtonBorder, lineWidth: 1)
                            }
                        }
                }
                .widgetAccentable()
                .accessibilityLabel(snapshot.canAddUpdate ? "Add update for \(snapshot.currentStageShortName ?? "milestone")" : "View milestone status")
            }
        } else {
            Link(destination: snapshot.viewProgressURL) {
                Text(snapshot.status == .signedOut ? "Sign in to Ufuq" : "View projects")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.primaryButtonText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(palette.primaryButtonFill, in: Capsule())
            }
            .widgetAccentable()
        }
    }
}

private struct WidgetBrandMark: View {
    var body: some View {
        Image("UfuqLogo")
            .resizable()
            .scaledToFit()
            .frame(width: 28, height: 22)
            .accessibilityHidden(true)
    }
}

private struct OrbitalProgressArc: View {
    let progress: Double
    let palette: WidgetPalette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            let rect = CGRect(origin: .zero, size: geometry.size)
            let clamped = min(1, max(0, progress))
            let fullArc = arcPath(in: rect)
            let trimmedArc = fullArc.trimmedPath(from: 0, to: CGFloat(clamped))
            let dotPoint = clamped > 0.001
                ? (trimmedArc.currentPoint ?? startPoint(in: rect))
                : startPoint(in: rect)

            ZStack {
                fullArc
                    .stroke(
                        palette.track,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )

                if clamped > 0.001 {
                    trimmedArc
                        .stroke(
                            palette.activeArcGradient,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .widgetAccentable()
                }

                Circle()
                    .fill(palette.gold)
                    .frame(width: 10, height: 10)
                    .overlay {
                        if colorScheme == .light {
                            Circle().strokeBorder(palette.ink.opacity(0.25), lineWidth: 1)
                        }
                    }
                    .position(dotPoint)
                    .widgetAccentable()
            }
        }
    }

    private func startPoint(in rect: CGRect) -> CGPoint {
        let inset: CGFloat = 6
        let bottomY = rect.maxY - 6
        return CGPoint(x: rect.minX + inset, y: bottomY)
    }

    private func arcPath(in rect: CGRect) -> Path {
        let inset: CGFloat = 6
        let bottomY = rect.maxY - 6
        let arcRise = max(14, rect.height - 14)
        let start = CGPoint(x: rect.minX + inset, y: bottomY)
        let end = CGPoint(x: rect.maxX - inset, y: bottomY)
        let control = CGPoint(x: rect.midX, y: bottomY - 2 * arcRise)

        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        return path
    }
}

#Preview("Small", as: .systemSmall) {
    UfuqProgressWidget()
} timeline: {
    ProgressWidgetEntry(date: .now, snapshot: .preview)
}

#Preview("Medium", as: .systemMedium) {
    UfuqProgressWidget()
} timeline: {
    ProgressWidgetEntry(date: .now, snapshot: .preview)
}
