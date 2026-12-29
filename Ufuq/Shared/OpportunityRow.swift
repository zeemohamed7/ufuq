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
    var showsThumbnail = true

    var body: some View {
        let coverURL = opportunity?.coverImage.flatMap { $0.secureURL.scheme == "https" ? $0.secureURL : nil }
        HStack(spacing: UfuqTheme.contentSpacing) {
            if showsThumbnail { OpportunityThumbnail(url: coverURL) }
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

extension Opportunity {
    func matchesDiscoverySearch(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) ||
            organizationName.localizedStandardContains(query) ||
            location.localizedStandardContains(query) ||
            skillClusters.contains {
                $0.displayName.localizedStandardContains(query) || $0.rawValue.localizedStandardContains(query)
            }
    }
}

struct OpportunityGrid: View {
    let opportunities: [Opportunity]
    let savedStore: SavedOpportunitiesStore
    @Binding var visibleCount: Int
    @Binding var selectedID: String?
    var showsBanner = false
    var showRequirements = false
    var showsTotal = true
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        let count = horizontalSizeClass == .regular && !typeSize.isAccessibilitySize ? 2 : 1
        return Array(repeating: GridItem(.flexible(), spacing: UfuqTheme.contentSpacing, alignment: .top), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: UfuqTheme.contentSpacing) {
            ForEach(opportunities.prefix(visibleCount)) { opportunity in
                OpportunityListingCard(opportunity: opportunity, savedStore: savedStore,
                                       selectedID: $selectedID, showsBanner: showsBanner, showRequirements: showRequirements) {
                    EmptyView()
                }
            }
        }
        if opportunities.count > 10 {
            UfuqPaginationControl(visibleCount: $visibleCount, total: opportunities.count, pageSize: 10)
        } else if showsTotal {
            Text(opportunities.count == 1 ? "1 opportunity" : "\(opportunities.count) opportunities")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct OpportunityListingCard<Details: View>: View {
    let opportunity: Opportunity
    let savedStore: SavedOpportunitiesStore
    @Binding var selectedID: String?
    var showsBanner = false
    var showRequirements = false
    @ViewBuilder let details: () -> Details

    var body: some View {
        UfuqGlassCard {
            Button {
                selectedID = opportunity.id
            } label: {
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    if showsBanner {
                        OpportunityPhotoBanner(opportunity: opportunity, height: 150, cornerRadius: 14)
                            .accessibilityHidden(true)
                    }
                    OpportunitySummaryRow(opportunity: opportunity, showsThumbnail: !showsBanner)
                    if showRequirements {
                        if let start = opportunity.startDate, let end = opportunity.endDate {
                            Text("\(start.formatted(date: .abbreviated, time: .omitted)) – \(end.formatted(date: .abbreviated, time: .omitted))")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        let requirements = [opportunity.eligibility, opportunity.cvRequired ? "CV required" : ""]
                            .filter { !$0.isEmpty }.joined(separator: " · ")
                        if !requirements.isEmpty {
                            Text(requirements).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if !opportunity.skillClusters.isEmpty {
                        Text(opportunity.skillClusters.map(\.displayName).joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens opportunity details")
            details()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    if opportunity.status == .closed {
                        SupervisionStatusBadge(text: "Closed", color: .secondary)
                    } else if let date = opportunity.applicationDeadline {
                        Text("\(date <= .now ? "Closed" : "Closes") \(date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline.weight(.medium))
                    } else {
                        Text("No closing date set").font(.subheadline)
                    }
                    if let date = savedStore.savedDate(for: opportunity.id) {
                        Text("Saved \(date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                OpportunityBookmarkButton(opportunity: opportunity, savedStore: savedStore)
                    .disabled(savedStore.loading)
            }
        }
    }
}
