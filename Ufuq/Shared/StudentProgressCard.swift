import SwiftUI

/// Shared student and project summary. Each workspace supplies its own actions.
struct StudentProgressCard<Actions: View>: View {
    let name: String
    var identifier: String? = nil
    var onViewStudent: (() -> Void)? = nil
    let status: String
    let statusColor: Color
    let project: String
    let milestone: String
    let approved: Int
    let total: Int
    let dueAt: Date?
    var supervisor: String? = nil
    @ViewBuilder let actions: () -> Actions

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var initials: String {
        name.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap { $0.first }.map(String.init).joined().uppercased()
    }

    var body: some View {
        UfuqCard {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                identity.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(status).font(.caption.weight(.bold)).foregroundStyle(statusColor)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(project).font(.subheadline.weight(.semibold))
                Text(milestone).font(.subheadline).foregroundStyle(.secondary)
            }

            if total > 0 {
                VStack(spacing: 8) {
                    HStack(spacing: total > 20 ? 2 : 4) {
                        ForEach(0..<total, id: \.self) { index in
                            Capsule()
                                .fill(index < approved ? UfuqTheme.action : UfuqTheme.border)
                                .frame(height: 5)
                        }
                    }
                    .accessibilityHidden(true)
                    layout {
                        Text("\(approved)/\(total) approved")
                            .accessibilityLabel("\(approved) of \(total) milestones approved")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let dueAt {
                            Text("Due \(dueAt.formatted(.dateTime.day().month(.abbreviated)))")
                                .fontWeight(.semibold)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            if let supervisor {
                Text(supervisor).font(.subheadline).foregroundStyle(.secondary)
            }

            actions()
        }
        .overlay(alignment: .leading) {
            Capsule().fill(statusColor).frame(width: 4).padding(.vertical, 8)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var identity: some View {
        if let onViewStudent {
            Button(action: onViewStudent) { studentLabel }
                .buttonStyle(.plain)
                .accessibilityHint("Opens student details")
        } else {
            studentLabel
        }
    }

    private var studentLabel: some View {
        HStack(spacing: 12) {
            Text(initials)
                .font(.caption.bold())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 40, height: 40)
                .background(UfuqTheme.action.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline.bold()).multilineTextAlignment(.leading)
                if let identifier, !identifier.isEmpty {
                    Text(identifier).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
