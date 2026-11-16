import SwiftUI

struct HomeView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                Text("YOUR NEXT HORIZON").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("Make room for\nyour next chapter.").font(.largeTitle.bold())
                UfuqCard {
                    Label("Your journey starts here", systemImage: "sparkles").font(.headline)
                    Text("Explore an opportunity, prepare your profile, and take the first step.")
                    NavigationLink("Browse opportunities") { DiscoveryView() }
                }
                Text("Your workspace").font(.title2.bold())
                NavigationLink { ApplicationsView() } label: {
                    UfuqCard { Label("My applications", systemImage: "doc.text"); Text("Keep track of your next steps.").font(.subheadline) }
                }.buttonStyle(.plain)
                NavigationLink { AchievementsView() } label: {
                    UfuqCard { Label("Your horizon", systemImage: "star"); Text("Growth through meaningful experience.").font(.subheadline) }
                }.buttonStyle(.plain)
                Text("Sample content · Demo mode").font(.caption).foregroundStyle(.secondary)
            }.padding(UfuqTheme.spacing)
        }.background(UfuqTheme.background).navigationTitle("Home")
    }
}
