import SwiftUI
import UfuqModels

struct OpportunityRow: View {
    let opportunity: Opportunity

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(opportunity.title).font(.headline).foregroundStyle(UfuqTheme.ink)
            Text(opportunity.organizationName).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            Label(opportunity.location, systemImage: "mappin.and.ellipse")
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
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
    @Environment(\.accessibilityReduceMotion) private var reduced
    let opportunity: Opportunity
    let savedStore: SavedOpportunitiesStore

    var body: some View {
        let isSaved = savedStore.isSaved(opportunity.id)
        Button {
            Task { await savedStore.toggle(opportunity.id) }
        } label: {
            Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                .symbolEffect(.bounce, value: !reduced && isSaved)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSaved ? UfuqTheme.action : .secondary)
                .frame(width: 44, height: 44)
                .glassControl(selected: isSaved, radius: 22)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSaved)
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
                UfuqRemoteImage(url: url) { phase in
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
    var zoomSpace: Namespace.ID? = nil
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
                .matchedBanner(opportunity.id, in: zoomSpace)
            }
        }
        .animateRows(opportunities.prefix(visibleCount).map(\.id))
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
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Button {
                    selectedID = opportunity.id
                } label: {
                    GeometryReader { geometry in
                        OpportunityPhotoBanner(opportunity: opportunity,
                                               height: geometry.size.height, cornerRadius: 0)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                    }
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay(alignment: .bottomLeading) {
                        if opportunity.status == .closed || (opportunity.applicationDeadline.map { $0 <= .now } ?? false) {
                            Text("Closed").font(.caption.weight(.semibold))
                                .foregroundStyle(UfuqTheme.ink)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(UfuqTheme.surface, in: Capsule())
                                .padding(12)
                        }
                    }
                    .contentShape(.interaction, OpportunityImageNavigationShape(excludeLeading: layoutDirection == .rightToLeft))
                }
                .buttonStyle(OpportunityCardNavigationStyle())
                .accessibilityLabel("View opportunity, \(opportunity.title)")
                OpportunityBookmarkButton(opportunity: opportunity, savedStore: savedStore)
                    .disabled(savedStore.loading)
                    .padding(12)
            }
            Button {
                selectedID = opportunity.id
            } label: {
                cardDetails
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .contentShape(Rectangle())
                    .padding(16)
            }
            .buttonStyle(OpportunityCardNavigationStyle())
            .accessibilityHint("Opens opportunity details")
            if Details.self != EmptyView.self {
                details()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }

        }
        .foregroundStyle(UfuqTheme.ink)
        .ufuqGlass()
        .clipShape(RoundedRectangle(cornerRadius: UfuqTheme.radius, style: .continuous))
    }

    private var locationText: String {
        [opportunity.arrangement == .onsite ? "On-site" : opportunity.arrangement.rawValue.capitalized,
         opportunity.location].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var cardDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(opportunity.title).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText).accessibilityHidden(true)
            }
            Text(opportunity.organizationName).font(.subheadline)
                .foregroundStyle(UfuqTheme.secondaryText)
            if !locationText.isEmpty {
                Label(locationText, systemImage: "mappin.and.ellipse")
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            }
            if let start = opportunity.startDate, let end = opportunity.endDate {
                Label("\(start.formatted(date: .abbreviated, time: .omitted)) – \(end.formatted(date: .abbreviated, time: .omitted))",
                      systemImage: "calendar")
                    .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            }
            if showRequirements {
                let requirements = [opportunity.eligibility, opportunity.cvRequired ? "CV required" : ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                if !requirements.isEmpty {
                    Label(requirements, systemImage: "checklist")
                        .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            if !opportunity.skillClusters.isEmpty {
                Label(opportunity.skillClusters.map(\.displayName).joined(separator: " · "), systemImage: "sparkles")
                    .font(.caption.weight(.medium)).foregroundStyle(UfuqTheme.action)
            }
        }
    }
}

private struct OpportunityCardNavigationStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The image's navigation region omits the complete 68-point bookmark corner.
/// Disabled/loading Save controls therefore cannot pass taps through to details.
private struct OpportunityImageNavigationShape: Shape {
    var excludeLeading: Bool

    func path(in rect: CGRect) -> Path {
        let cornerWidth = min(68, rect.width)
        let cornerHeight = min(68, rect.height)
        var path = Path()
        path.addRect(CGRect(x: excludeLeading ? rect.minX + cornerWidth : rect.minX,
                            y: rect.minY, width: rect.width - cornerWidth, height: cornerHeight))
        path.addRect(CGRect(x: rect.minX, y: rect.minY + cornerHeight,
                            width: rect.width, height: rect.height - cornerHeight))
        return path
    }
}

private extension View {
    @ViewBuilder func matchedBanner(_ id: String, in space: Namespace.ID?) -> some View {
        if let space { matchedTransitionSource(id: id, in: space) }
        else { self }
    }
}
