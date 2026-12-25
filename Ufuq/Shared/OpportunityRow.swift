import SwiftUI
import UfuqModels

struct OpportunityRow: View {
    let opportunity: Opportunity

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(opportunity.title).font(.headline).foregroundStyle(UfuqTheme.ink)
            Text(opportunity.organizationName).font(.subheadline).foregroundStyle(.secondary)
            Label(opportunity.location, systemImage: "mappin.and.ellipse")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, UfuqTheme.compactSpacing)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct OpportunitySummaryRow: View {
    let opportunity: Opportunity?

    var body: some View {
        let coverURL = opportunity?.coverImage.flatMap { $0.secureURL.scheme == "https" ? $0.secureURL : nil }
        HStack(spacing: UfuqTheme.contentSpacing) {
            OpportunityThumbnail(url: coverURL)
            VStack(alignment: .leading, spacing: 4) {
                Text(opportunity?.title ?? "Opportunity unavailable").font(.headline)
                if let opportunity {
                    Text(opportunity.organizationName).font(.subheadline)
                    let meta = [opportunity.arrangement.rawValue.capitalized, opportunity.location]
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                    if !meta.isEmpty { Text(meta).font(.footnote).foregroundStyle(.secondary) }
                } else {
                    Text("This listing may have closed or been removed.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption.bold())
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}

struct OpportunityBookmarkButton: View {
    let opportunity: Opportunity
    let savedStore: SavedOpportunitiesStore

    var body: some View {
        let isSaved = savedStore.isSaved(opportunity.id)
        Button {
            Task { await savedStore.toggle(opportunity.id) }
        } label: {
            Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSaved ? UfuqTheme.action : .secondary)
                .frame(width: 44, height: 44)
                .glassControl(selected: isSaved, radius: 22)
        }
        .buttonStyle(.plain)
        .disabled(savedStore.busyIDs.contains(opportunity.id))
        .accessibilityLabel(isSaved ? "Remove from saved" : "Save opportunity")
        .accessibilityValue(opportunity.title)
    }
}

private struct OpportunityThumbnail: View {
    let url: URL?

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [UfuqTheme.action.opacity(0.45), UfuqTheme.ink.opacity(0.85)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "briefcase")
                .font(.title3)
                .foregroundStyle(UfuqTheme.onAction.opacity(0.9))
        }
    }
}
