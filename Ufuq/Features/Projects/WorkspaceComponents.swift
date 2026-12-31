import SwiftUI
import UfuqModels

/// Local Figma tokens; existing screens retain their approved shared styling.
enum WorkspaceStyle {
    static let inset: CGFloat = 24
    static let moodle = URL(string: "https://moodle.polytechnic.bh/moodle/login/index.php")!
    static let teams = URL(string: "https://teams.microsoft.com/")!
}

struct WorkspacePage<Content: View>: View {
    let title: String
    var presentation: WorkspacePresentation = .pushed
    var keyboardDismissMode: ScrollDismissesKeyboardMode = .automatic
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) { content }
                .padding(.horizontal, WorkspaceStyle.inset).padding(.vertical, 16)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(keyboardDismissMode)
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


/// Shared workspace layout for every role; large text uses a single column.
struct WorkspaceActionGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                 count: textSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
            content
        }
        .buttonStyle(.plain)
    }
}

struct WorkspaceActionTile: View {
    let title: String
    let icon: String
    let tint: Color
    var subtitle: String? = nil
    var badge = 0
    var badgeLabel = "unread"
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .title2) private var iconSize: CGFloat = 22
    @ScaledMetric(relativeTo: .title2) private var iconBox: CGFloat = 26
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 15
    @ScaledMetric(relativeTo: .subheadline) private var tileHeight: CGFloat = 108

    var body: some View {
        tileContent
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: tileHeight,
                   maxHeight: textSize.isAccessibilitySize ? nil : tileHeight,
                   alignment: .leading)
        .foregroundStyle(UfuqTheme.ink)
        .ufuqGlass(interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
    }

    private var tileContent: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .regular, design: .default))
                .imageScale(.medium)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint)
                .frame(width: iconBox, height: iconBox, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        UfuqUnreadBadge(count: badge)
                            .accessibilityLabel("\(badge) \(badgeLabel)")

                    }
                }
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: labelSize, weight: .semibold, design: .default))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText).accessibilityHidden(true)
            }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct ProjectCollaborationTiles: View {
    let projectID: String

    var body: some View {
        NavigationLink { MeetingsView(projectID: projectID) } label: {
            WorkspaceActionTile(title: "Meetings", icon: "calendar", tint: UfuqTheme.action)
        }
        ProjectDiscussionCard(projectID: projectID, tile: true)
        NavigationLink { ProjectFilesView(projectID: projectID) } label: {
            WorkspaceActionTile(title: "Shared files", icon: "doc", tint: UfuqTheme.action)
        }
    }
}


struct WorkspaceQuickActions<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        WorkspaceSection(title: "Quick Actions") {
            WorkspaceActionGrid(content: content)
        }
    }
}


struct ProjectMissionHeader: View {
    let project: Project

    private var completed: Bool { project.status == .completed }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if completed {
                Label("Project completed", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.success)
            } else {
                Label("MISSION CONTROL", systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
            }
            Text(project.title).font(.title2.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if completed {
                if let date = project.completedAt {
                    Text(date, style: .date)
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            } else {
                Label(project.status.rawValue.capitalized,
                      systemImage: project.status == .active ? "circle.fill" : "xmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(project.status == .active ? UfuqTheme.success : UfuqTheme.action)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ufuqGlass(tint: completed ? UfuqTheme.success.opacity(0.14) : UfuqTheme.action.opacity(0.07))
    }
}
