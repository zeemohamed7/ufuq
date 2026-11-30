import SwiftUI

/// Local Figma tokens; existing screens retain their approved shared styling.
enum WorkspaceStyle {
    static let inset: CGFloat = 24
    static let moodle = URL(string: "https://moodle.polytechnic.bh/moodle/login/index.php")!
    static let teams = URL(string: "https://teams.microsoft.com/")!
}

struct WorkspaceBackground: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                UfuqTheme.background
                Image("WorkspaceViolet").resizable().frame(width: 600, height: 600).blur(radius: 85)
                    .position(x: geometry.size.width * 0.84, y: 225)
                Image("WorkspaceHorizon").resizable().frame(width: 420, height: 390).blur(radius: 80)
                    .position(x: 40, y: 695)
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct WorkspacePage<Content: View>: View {
    let title: String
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
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

struct WorkspaceActionStyle: ButtonStyle {
    var primary = false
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
            .background(fill, in: RoundedRectangle(cornerRadius: primary ? 32 : 12))
            .overlay { RoundedRectangle(cornerRadius: primary ? 32 : 12).strokeBorder(UfuqTheme.border) }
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

struct WorkspaceSummary: View {
    var action = "Open journey map →"
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ProjectWorkspaceSample.project.title).font(.headline)
            Text("Dr House · \(ProjectWorkspaceSample.approvedCount) of \(ProjectWorkspaceSample.milestones.count) milestones approved")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Image("WorkspacePlanets").resizable().scaledToFit()
                .frame(maxWidth: .infinity).accessibilityHidden(true)
            Text("Reflection 3 · Changes requested").font(.subheadline.weight(.semibold))
            Text("Due 22 Oct · Submit on Moodle").font(.caption).foregroundStyle(.secondary)
            Text(action).font(.caption.weight(.medium)).foregroundStyle(UfuqTheme.action)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .foregroundStyle(UfuqTheme.ink)
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
    }
}
