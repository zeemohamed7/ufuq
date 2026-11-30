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
    @State private var showingMilestones = false
    @State private var resource: WorkspaceResource?

    var body: some View {
        WorkspacePage(title: "Project workspace") {
            Text("Campus Companion").font(.caption)
            Button { showingMilestones = true } label: { WorkspaceSummary() }.buttonStyle(.plain)
            UfuqCard {
                Text("CURRENT · CHECKPOINT").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("Due 22 Oct · 3 days remaining").font(.subheadline.weight(.semibold))
                Text("Changes requested: add test evidence and clarify your contribution.").font(.subheadline)
                Link("Go to Moodle", destination: WorkspaceStyle.moodle).buttonStyle(WorkspaceActionStyle(primary: true))
            }
            WorkspaceSection(title: "Your team") {
                NavigationLink { ProjectDiscussionView() } label: {
                    UfuqCard {
                        Text("Dr House\nAcademic supervisor").font(.subheadline)
                        Text("Noor Ahmed · Interface & testing\nAli Hassan · Development\nMaryam Isa · Research & accessibility")
                            .font(.footnote).foregroundStyle(.secondary)
                        Text("View collaborators →").font(.footnote).foregroundStyle(UfuqTheme.action)
                    }
                }.buttonStyle(.plain)
            }
            WorkspaceSection(title: "Coming up") {
                NavigationLink { ProjectMeetingView() } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Supervisor check-in").font(.subheadline.weight(.semibold))
                        Text("23 Oct, 10:00 · Bring updated test results").font(.subheadline)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button("View 7 milestones & deliverables") { showingMilestones = true }
                    .buttonStyle(WorkspaceActionStyle())
            }
            WorkspaceSection(title: "Activity") {
                UfuqCard {
                    Button { showingMilestones = true } label: {
                        activity("Dr House requested changes", detail: "Today, 09:10 · Checkpoint feedback")
                    }.buttonStyle(.plain)
                    activity("Noor added an interface prototype", detail: "18 Oct, 15:40 · Moodle evidence recorded")
                    activity("First Contact approved", detail: "15 Oct · Third stage approved")
                }
            }
            WorkspaceSection(title: "Project resources") {
                UfuqCard {
                    ForEach(WorkspaceResource.allCases) { item in
                        Button { resource = item } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.rawValue).font(.subheadline)
                                Text(item.subtitle).font(.footnote).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            NavigationLink("Report a blocker") { ProjectBlockerView() }.buttonStyle(WorkspaceActionStyle())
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
            Link("Go to Microsoft Teams", destination: WorkspaceStyle.teams).buttonStyle(WorkspaceActionStyle())
            NavigationLink("Open project discussion") { ProjectDiscussionView() }.buttonStyle(WorkspaceActionStyle())
            Text("Demo · Snapshot: 19 October 2026. Dates and activity are sample records, not live progress.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showingMilestones) { WorkspaceMilestonesPreview() }
        .sheet(item: $resource) { item in WorkspaceResourceView(resource: item) }
    }

    private func activity(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }
}
