import SwiftUI
import UfuqModels

struct OpportunitySkillsSheet: View {
    @Binding var selected: [SkillCluster]
    let listingText: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @FocusState private var searching: Bool

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var suggestions: [SkillCluster] {
        let text = " " + listingText.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ") + " "
        return SkillCluster.allCases.filter { cluster in
            !selected.contains(cluster) && cluster.postingKeywords.contains { text.contains(" " + $0 + " ") }
        }.prefix(4).map { $0 }
    }
    private var clusters: [SkillCluster] {
        SkillCluster.allCases.filter { query.isEmpty || $0.postingTitle.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Add Skills").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("Close skills sheet")
            }.padding(.horizontal, 20).padding(.top, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Choose the skill clusters students will develop.").font(.subheadline)
                    HStack {
                        Image(systemName: "magnifyingglass").accessibilityHidden(true)
                        TextField("Search skill clusters", text: $search).focused($searching)
                            .accessibilityLabel("Search skill clusters")
                    }.padding(14).frame(minHeight: 48)
                        .background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(searching ? UfuqTheme.action : UfuqTheme.border, lineWidth: searching ? 2 : 1) }
                    if !selected.isEmpty {
                        caption("Selected · \(selected.count)")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], alignment: .leading, spacing: 8) {
                            ForEach(selected, id: \.self) { choice in
                                Button { toggle(choice) } label: {
                                    HStack(spacing: 8) { Text(choice.postingTitle); Image(systemName: "xmark") }
                                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 44)
                                        .background(UfuqTheme.action.opacity(0.12), in: Capsule())
                                }.accessibilityLabel("Remove \(choice.postingTitle)")
                            }
                        }
                    }
                    if query.isEmpty && !suggestions.isEmpty {
                        caption("Suggested for This Listing")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], alignment: .leading, spacing: 8) {
                            ForEach(suggestions, id: \.self) { choice in
                                Button { toggle(choice) } label: {
                                    Label(choice.postingTitle, systemImage: "plus").font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 12).frame(minHeight: 44)
                                        .overlay { Capsule().stroke(UfuqTheme.action, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                                }.foregroundStyle(UfuqTheme.action)
                            }
                        }
                    }
                    caption(query.isEmpty ? "All Clusters" : "Matching Clusters")
                    if clusters.isEmpty {
                        Text("No matching skill clusters.").padding(.vertical, 12)
                    }
                    VStack(spacing: 0) {
                        ForEach(clusters, id: \.self) { cluster in
                            clusterRow(cluster)
                            if cluster != clusters.last { Divider() }
                        }
                    }.background(UfuqTheme.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).stroke(UfuqTheme.border).allowsHitTesting(false) }
                }.padding(20)
            }.scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Done · \(selected.count) \(selected.count == 1 ? "cluster" : "clusters")") { dismiss() }
                .buttonStyle(UfuqPrimaryButtonStyle()).padding(.horizontal, 20).padding(.vertical, 12)
                .background(UfuqTheme.surface)
        }
        .foregroundStyle(UfuqTheme.ink).tint(UfuqTheme.action)
        .background { WorkspaceBackground() }
        .presentationDetents([.fraction(0.85), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackgroundInteraction(.disabled)
    }

    private func caption(_ value: String) -> some View {
        Text(value).font(.caption.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }
    private func toggle(_ cluster: SkillCluster) {
        if selected.contains(cluster) { selected.removeAll { $0 == cluster } }
        else { selected.append(cluster) }
    }
    private func clusterRow(_ cluster: SkillCluster) -> some View {
        let isSelected = selected.contains(cluster)
        return Button { toggle(cluster) } label: {
            HStack(spacing: 12) {
                Image(systemName: cluster.postingSymbol).frame(width: 36, height: 36)
                    .foregroundStyle(UfuqTheme.action)
                    .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                Text(cluster.postingTitle).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if isSelected {
                    Text("Selected").font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(UfuqTheme.onAction).background(UfuqTheme.action, in: Capsule())
                }
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").foregroundStyle(UfuqTheme.action)
            }.padding(12).frame(minHeight: 60)
        }.accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }
}

extension SkillCluster {
    // Transparent, local keyword suggestions; no inferred student data or AI service.
    var postingKeywords: [String] {
        switch self {
        case .communication: ["communication", "presentations", "writing", "customers", "reports"]
        case .teamwork: ["team", "teamwork", "collaboration", "collaborate"]
        case .problemSolving: ["problem solving", "analysis", "analyse", "analyze", "testing", "debugging"]
        case .planningAndOrganization: ["planning", "organize", "organise", "scheduling", "project management"]
        case .learning: ["learning", "learn", "research", "training"]
        case .initiativeAndEnterprise: ["initiative", "enterprise", "entrepreneurship", "innovation", "startup"]
        case .selfManagement: ["self management", "independent", "independently", "time management"]
        case .technology: ["technology", "programming", "software", "mobile", "apps", "ui", "web", "python", "network", "automation", "development"]
        }
    }

    var postingSymbol: String {
        switch self {
        case .communication: "bubble.left"
        case .teamwork: "person.2"
        case .problemSolving: "lightbulb"
        case .planningAndOrganization: "calendar"
        case .learning: "book"
        case .initiativeAndEnterprise: "bolt"
        case .selfManagement: "clock"
        case .technology: "chevron.left.forwardslash.chevron.right"
        }
    }
}
