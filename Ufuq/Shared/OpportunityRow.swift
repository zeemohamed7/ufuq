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
