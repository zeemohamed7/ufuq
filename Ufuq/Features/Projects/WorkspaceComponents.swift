import SwiftUI

/// Local Figma tokens; existing screens retain their approved shared styling.
enum WorkspaceStyle {
    static let inset: CGFloat = 24
    static let moodle = URL(string: "https://moodle.polytechnic.bh/moodle/login/index.php")!
    static let teams = URL(string: "https://teams.microsoft.com/")!
}

struct WorkspacePage<Content: View>: View {
    let title: String
    var presentation: WorkspacePresentation = .pushed
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) { content }
                .padding(.horizontal, WorkspaceStyle.inset).padding(.vertical, 16)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .workspaceScreenTitle(title, presentation: presentation)
    }
}

struct WorkspaceActionStyle: ButtonStyle {
    var primary = false
    var pill = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let fill = primary ? (scheme == .dark ? Color(red: 182/255, green: 156/255, blue: 1) : UfuqTheme.ink) : UfuqTheme.surface
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(primary ? (scheme == .dark ? UfuqTheme.background : UfuqTheme.surface) : UfuqTheme.ink)
            .background(fill, in: RoundedRectangle(cornerRadius: primary || pill ? 32 : UfuqTheme.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: primary || pill ? 32 : UfuqTheme.controlRadius).strokeBorder(UfuqTheme.border) }
            .opacity(enabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

struct WorkspaceSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            content
        }
    }
}

struct WorkspaceQuickActions<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ViewBuilder var content: Content

    var body: some View {
        WorkspaceSection(title: "Quick Actions") {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 12),
                                count: textSize.isAccessibilitySize ? 1 : 2)
            LazyVGrid(columns: columns, spacing: 12) {
                content
            }
            .buttonStyle(.plain)
        }
    }
}

struct WorkspaceActionTile: View {
    let title: String
    let icon: String
    let tint: Color
    var subtitle: String?
    var badge = 0
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Image(systemName: icon).font(.title2).foregroundStyle(tint).accessibilityHidden(true)
                Spacer(minLength: 0)
                if badge > 0 {
                    Text("\(badge)").font(.caption.bold()).foregroundStyle(.black)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(UfuqTheme.gold, in: Capsule())
                        .accessibilityLabel("\(badge) unread")
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 144, alignment: .topLeading)
        .foregroundStyle(UfuqTheme.ink)
        .ufuqGlass(interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
    }
}
