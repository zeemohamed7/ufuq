import SwiftUI

struct ProjectMeetingView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        WorkspacePage(title: "Meet in Teams") {
            Text("Campus Companion · Dr House").font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 5) {
                Text("Midpoint review").font(.headline)
                Text("Discuss progress and next steps with Dr House.").font(.subheadline).foregroundStyle(.secondary)
            }.padding(.vertical, 12)
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                Text("Proposed time").font(.headline)
                Text("23 Oct 2026 · 10:00–10:30 · Bahrain time\nConfirm availability in Teams.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Sample meeting from the prototype. No meeting has been booked.").font(.footnote).foregroundStyle(.secondary)
            Link("Open Teams ↗", destination: WorkspaceStyle.teams).buttonStyle(WorkspaceActionStyle(primary: true))
            Link("Add sample to calendar", destination: calendarURL).buttonStyle(WorkspaceActionStyle())
            Button("Back") { dismiss() }.buttonStyle(WorkspaceActionStyle())
        }
    }

    private var calendarURL: URL {
        var url = URLComponents(string: "https://calendar.google.com/calendar/render")!
        url.queryItems = [URLQueryItem(name: "action", value: "TEMPLATE"),
                         URLQueryItem(name: "text", value: "Demo supervision call · Campus Companion"),
                         URLQueryItem(name: "dates", value: "20261023T100000/20261023T103000"),
                         URLQueryItem(name: "ctz", value: "Asia/Bahrain"),
                         URLQueryItem(name: "location", value: "Microsoft Teams"),
                         URLQueryItem(name: "details", value: "Prototype sample only. Confirm availability with your supervisor.")]
        return url.url!
    }
}
