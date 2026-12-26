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
    var compact = false
    var overdue = false
    @ViewBuilder let actions: () -> Actions

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var initials: String {
        name.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap { $0.first }.map(String.init).joined().uppercased()
    }

    var body: some View {
        Group {
            if compact {
                content
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .ufuqGlass(radius: 18)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(statusColor).frame(width: 4).allowsHitTesting(false)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                UfuqCard { content }
                    .overlay(alignment: .leading) {
                        Capsule().fill(statusColor).frame(width: 4).padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : UfuqTheme.contentSpacing) {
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

            if compact && milestone.isEmpty {
                Text(project).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            } else if compact {
                Text("\(Text(project).fontWeight(.semibold))\(Text(" · \(milestone)").foregroundStyle(UfuqTheme.secondaryText))")
                    .font(.subheadline)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(project).font(.subheadline.weight(.semibold))
                    Text(milestone).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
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
                                .foregroundStyle(overdue ? UfuqTheme.destructive : UfuqTheme.secondaryText)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
                }
            }

            if let supervisor {
                Text(supervisor).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }

            let actionLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 10))
            actionLayout {
                actions()
                if let onViewStudent {
                    Button("Details", action: onViewStudent)
                        .buttonStyle(.plain)
                        .foregroundStyle(UfuqTheme.ink)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Student details for \(name)")
                }
            }
            .font(.subheadline.weight(.semibold))
            .tint(UfuqTheme.action)
            .frame(maxWidth: .infinity, alignment: .trailing)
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
                    Text(identifier).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

enum StudentListSort: String, CaseIterable, Identifiable {
    case actionPriority = "Action priority"
    case studentNameOrID = "Student name or ID"
    case projectName = "Project name"
    case checkpointDueDate = "Checkpoint due date"
    case milestoneCompletion = "Milestone completion"

    var id: String { rawValue }
    var title: String { rawValue }
}

struct StudentListSearchBar: View {
    @Binding var search: String
    @Binding var sort: StudentListSort
    let includesStudentID: Bool
    var hasScope = false
    let resetFilters: () -> Void

    var body: some View {
        HStack(spacing: UfuqTheme.compactSpacing) {
            UfuqSearchField(title: includesStudentID ? "Search name, ID or project" : "Search name or project",
                            text: $search)
            Menu {
                Picker("Sort by", selection: $sort) {
                    ForEach(StudentListSort.allCases) { option in
                        Text(option == .studentNameOrID && !includesStudentID ? "Student name" : option.title)
                            .tag(option)
                    }
                }.pickerStyle(.menu)
                Button("Reset filters", systemImage: "arrow.counterclockwise") {
                    sort = .actionPriority
                    resetFilters()
                }
            } label: {
                let scoped = hasScope || sort != .actionPriority
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(scoped ? UfuqTheme.action : UfuqTheme.ink)
                    .frame(width: 52, height: 52)
                    .ufuqGlass(radius: 16, tint: scoped ? UfuqTheme.accent.opacity(0.18) : nil)
            }
            .accessibilityLabel("Sort and reset filters")
        }
    }
}
