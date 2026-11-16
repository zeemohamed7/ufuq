import SwiftUI

struct ProfileView: View {
    @Environment(DemoSession.self) private var session
    var body: some View {
        List {
            Section("Demo session") {
                Label(session.role?.title ?? "Guest", systemImage: "person.crop.circle")
                Text("You are exploring sample content. Authentication and profile editing will be connected later.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Switch demo role", role: .destructive) { session.signOut() }
            }
        }.scrollContentBackground(.hidden).background(UfuqTheme.background).navigationTitle("Profile")
    }
}
