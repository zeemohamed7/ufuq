import SwiftUI

struct UfuqPaginationControl: View {
    @Binding var visibleCount: Int
    let total: Int
    let pageSize: Int

    var body: some View {
        if total > 0 {
            HStack(spacing: UfuqTheme.compactSpacing) {
                Text("Showing \(min(visibleCount, total)) of \(total)")
                    .font(.footnote)
                    .foregroundStyle(UfuqTheme.secondaryText)
                Spacer()
                if visibleCount < total {
                    Button {
                        visibleCount = min(visibleCount + pageSize, total)
                    } label: {
                        Label("Show more", systemImage: "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(UfuqTheme.action)
                }
            }
        }
    }
}
