import SwiftUI

/// Demo entry only. AppTabs keeps authenticated accounts behind the live-data gate.
struct ProjectsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text("Demo workspace · Sample placement").font(.subheadline).foregroundStyle(.secondary)
                NavigationLink { ProjectWorkspaceView() } label: {
                    WorkspaceSummary(action: "Open project workspace →")
                }.buttonStyle(.plain)
                Text("An accepted opportunity becomes your project workspace. This example uses the October snapshot from the prototype.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(WorkspaceStyle.inset)
        }
        .background { WorkspaceBackground() }
        .navigationTitle("Journey")
    }
}

struct ProjectWorkspaceView: View {
    @Environment(DemoSession.self) private var session
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showingMilestones = false
    @State private var resource: WorkspaceResource?

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: textSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        WorkspacePage(title: "Project workspace") {
            Button { showingMilestones = true } label: {
                Image("WorkspacePlanets").resizable().scaledToFit()
                    .frame(maxWidth: .infinity).padding(.top, 12)
                    .padding(.bottom, 8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Campus Companion, 3 of 7 milestones approved. View milestones and feedback")

            VStack(alignment: .leading, spacing: 12) {
                Text("Current Checkpoint").font(.headline)
                Button { resource = .evidence } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Evidence guide").font(.subheadline.weight(.medium))
                        Text("What to include in your checkpoint").font(.subheadline).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Link("Go to Moodle", destination: WorkspaceStyle.moodle)
                    .buttonStyle(WorkspaceActionStyle(primary: true))
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border) }
            .shadow(color: UfuqTheme.action.opacity(0.18), radius: 16, y: 2)

            WorkspaceSection(title: "Activity") {
                VStack(spacing: 0) {
                    Button { showingMilestones = true } label: {
                        WorkspaceTimelineRow(title: "Changes requested", detail: "Dr House · Add test evidence and clarify your contribution", tint: UfuqTheme.action)
                    }
                    WorkspaceTimelineRow(title: "Prototype added", detail: "Noor · 18 Oct, 15:40", tint: UfuqTheme.action)
                    Button { showingMilestones = true } label: {
                        WorkspaceTimelineRow(title: "First Contact approved", detail: "15 Oct · Third milestone approved", tint: .yellow)
                    }
                    NavigationLink { ProjectMeetingView() } label: {
                        WorkspaceTimelineRow(title: "Supervisor check-in", detail: "23 Oct, 10:00 · View meeting details", tint: .blue, last: true)
                    }
                }.buttonStyle(.plain)
            }.padding(.top, 16)

            WorkspaceSection(title: "Quick actions") {
                LazyVGrid(columns: columns, spacing: 12) {
                    Link(destination: WorkspaceStyle.teams) {
                        WorkspaceActionTile(title: "Go to MS Teams", icon: "person.3.fill", tint: UfuqTheme.action)
                    }
                    NavigationLink { ProjectDiscussionView() } label: {
                        WorkspaceActionTile(title: "Project discussion", icon: "bubble.left.and.bubble.right", tint: .yellow)
                    }
                    NavigationLink { ProjectBlockerView() } label: {
                        WorkspaceActionTile(title: "Report a blocker", icon: "flag.fill", tint: .red)
                    }
                    Button { resource = .brief } label: {
                        WorkspaceActionTile(title: "Project brief", icon: "doc", tint: .blue)
                    }
                }.buttonStyle(.plain)
            }.padding(.top, 12)

            DisclosureGroup("Project team") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Campus Companion · Dr House").font(.subheadline.weight(.medium))
                    Text("Noor Ahmed · Interface & testing\nAli Hassan · Development\nMaryam Isa · Research & accessibility")
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            }.font(.subheadline)
            if !session.workspaceBlockers.isEmpty {
                WorkspaceSection(title: "Local demo reports") {
                    ForEach(Array(session.workspaceBlockers.enumerated()), id: \.offset) { _, report in
                        UfuqCard {
                            Text(report.category).font(.subheadline.weight(.semibold))
                            Text(report.blocked).font(.subheadline)
                            Text("Tried: \(report.tried)").font(.footnote)
                            Text("Help needed: \(report.help)").font(.footnote)
                            Text("Saved in this session · Not sent").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingMilestones) { WorkspaceMilestonesPreview() }
        .sheet(item: $resource) { item in WorkspaceResourceView(resource: item) }
    }
}

private struct WorkspaceTimelineRow: View {
    let title: String
    let detail: String
    let tint: Color
    var last = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Color.clear.frame(width: 16)
                .overlay(alignment: .top) {
                    GeometryReader { geometry in
                        if !last {
                            Rectangle().fill(UfuqTheme.border)
                                .frame(width: 2, height: max(0, geometry.size.height - 12))
                                .offset(x: 7, y: 12)
                        }
                        Circle().fill(tint).frame(width: 14, height: 14).offset(x: 1, y: 5)
                    }
                }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .padding(.bottom, last ? 0 : 24)
        }.fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
    }
}

private struct WorkspaceActionTile: View {
    let title: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: icon).font(.title2).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 144, alignment: .topLeading)
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay { RoundedRectangle(cornerRadius: UfuqTheme.radius).strokeBorder(UfuqTheme.border) }
        .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.radius))
    }
}
