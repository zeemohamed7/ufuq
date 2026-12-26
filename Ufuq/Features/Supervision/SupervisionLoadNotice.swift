import SwiftUI

struct SupervisionLoadNotice: View {
    let snapshot: SupervisionSnapshot
    var body: some View {
        if snapshot.isLoadingDetails || !snapshot.warnings.isEmpty {
            UfuqCard {
                if snapshot.isLoadingDetails {
                    UfuqLoadingView("Students loaded. Loading names and progress…")
                }
                if !snapshot.warnings.isEmpty {
                    Label("Some Details Are Unavailable", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text("Students remain listed. Progress totals and action queues may be incomplete. Pull to refresh to retry.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    ForEach(snapshot.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(UfuqTheme.secondaryText) }
                }
            }
        }
    }
}
