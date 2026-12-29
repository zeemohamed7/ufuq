import SwiftUI

struct SupervisionLoadNotice: View {
    let snapshot: SupervisionSnapshot
    var body: some View {
        if !snapshot.warnings.isEmpty {
            UfuqCard {
                Label("Some Details Are Unavailable", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text("Students remain listed. Progress totals and action queues may be incomplete. Pull to refresh to retry.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                ForEach(snapshot.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(UfuqTheme.secondaryText) }
            }
        }
    }
}
