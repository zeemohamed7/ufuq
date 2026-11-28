import SwiftUI

struct HomeView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text("Demo workspace").font(.subheadline).foregroundStyle(.secondary)
                Text("Find your next opportunity").font(.largeTitle.bold())
                Text("Explore placements and projects that match your interests.")
                    .foregroundStyle(.secondary)
                NavigationLink { DiscoveryView() } label: {
                    Label("Browse opportunities", systemImage: "safari")
                }.buttonStyle(UfuqPrimaryButtonStyle())

                VStack(alignment: .leading, spacing: 0) {
                    Text("Your workspace").font(.title2.bold()).padding(.bottom, UfuqTheme.compactSpacing)
                    NavigationLink { ApplicationsView() } label: {
                        WorkspaceRow(title: "My applications", subtitle: "Track applications and next steps.", symbol: "doc.text")
                    }.buttonStyle(.plain)
                    Divider()
                    NavigationLink { AchievementsView() } label: {
                        WorkspaceRow(title: "Achievements", subtitle: "See milestones in your development.", symbol: "star")
                    }.buttonStyle(.plain)
                }.padding(.top, UfuqTheme.contentSpacing)
                Text("Sample content. Demo changes are not saved to your account.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
        }.background(UfuqTheme.background).navigationTitle("Home")
    }
}
