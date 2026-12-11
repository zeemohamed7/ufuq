import SwiftUI
import UfuqModels

/// Submitted snapshots only; private student profiles and draft applications are not read.
struct OpportunityApplicantsView: View {
    let listing: Opportunity
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var applicants: [Application] = []
    @State private var loading = true
    @State private var error: String?
    var body: some View {
        WorkspacePage(title: "Review applicants") {
            Text(listing.title).font(.title2.bold())
            Text("New applications have not entered review yet.").font(.subheadline)
            if loading { ProgressView("Loading applicants…") }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                Button("Retry") { Task { await load() } }.frame(minHeight: 44)
            }
            if !loading && error == nil && applicants.isEmpty {
                ContentUnavailableView("No applications yet", systemImage: "person.2")
            }
            ForEach(applicants) { application in
                UfuqCard {
                    Text(application.snapshot?.displayName ?? "Student name not supplied").font(.headline)
                    Text(application.status == .submitted ? "New · Awaiting review" : application.status.rawValue.capitalized)
                        .font(.subheadline).foregroundStyle(UfuqTheme.action)
                    if let programme = application.snapshot?.programme { Text(programme).font(.subheadline) }
                    if let date = application.submittedAt { Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption) }
                    DisclosureGroup("Application details") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Motivation").font(.headline)
                            Text(application.motivation)
                            Text("Relevant experience").font(.headline)
                            Text(application.relevantExperience)
                            Text("Review decisions are not available yet.").font(.footnote)
                        }.padding(.vertical, 12)
                    }.frame(minHeight: 44)
                }
            }
            Color.clear.frame(height: 32).accessibilityHidden(true)
        }.task(id: authentication.account?.id) { await load() }
            .refreshable { await load() }.toolbar(.visible, for: .tabBar)
    }
    private func load() async {
        guard let uid = authentication.account?.id else { return }
        loading = true; error = nil; applicants = []
        defer { loading = false }
        do {
            let loaded = try await OpportunityPostingService().applicants(opportunityID: listing.id, uid: uid)
            guard authentication.account?.id == uid, !Task.isCancelled else { return }
            applicants = loaded
        } catch { self.error = error.localizedDescription }
    }
}
