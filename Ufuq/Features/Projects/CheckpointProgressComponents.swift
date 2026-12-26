import SwiftUI

struct CheckpointStatusLabel: View {
    let title: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }
}

struct CheckpointApprovalProgress: View {
    let approved: Int
    let applicable: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if applicable > 0 {
                ProgressView(value: Double(approved), total: Double(applicable))
                    .tint(UfuqTheme.action)
                    .accessibilityLabel("Approved milestones")
                Text("\(approved) of \(applicable) milestones approved")
                    .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            } else {
                Text("No applicable stages").font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }
}

struct CheckpointProgressSummary: View {
    let title: String
    let status: String
    let tint: Color
    let due: Date?
    let approved: Int
    let applicable: Int
    var onReview: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text("Current checkpoint").font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.secondaryText)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            CheckpointStatusLabel(title: status, tint: tint)
            if let due {
                Label("Due \(due.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
            CheckpointApprovalProgress(approved: approved, applicable: applicable)
            if let onReview {
                Button(action: onReview) {
                    Label("Review submission", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .ufuqGlass(tint: UfuqTheme.accent.opacity(0.12))
    }
}

struct CheckpointProgressSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UfuqTheme.spacing)
        .ufuqGlass()
    }
}
