import SwiftUI
import UfuqModels

struct ProjectList: View {
    let projects: [Project]
    let role: UserRole
    var activeOnly = false
    var needsWelcome: (Project) -> Bool = { _ in false }
    let select: (Project) -> Void
    @State private var search = ""
    @State private var status: ProjectStatus?
    @State private var visibleCount = 10

    private var options: [ProjectStatus?] {
        var result: [ProjectStatus?] = [nil, .active, .completed]
        if projects.contains(where: { $0.status == .cancelled }) { result.append(.cancelled) }
        return result
    }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = projects.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
        let filtered = matches.filter { status == nil || $0.status == status }
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            UfuqSearchFilters {
                UfuqSearchField(title: "Search projects", text: $search)
                if !activeOnly {
                    UfuqFilterBar(label: "Project status", selection: $status, options: options,
                                  title: { option in
                        guard let option else { return "All \(matches.count)" }
                        return "\(option.rawValue.capitalized) \(matches.filter { $0.status == option }.count)"
                    }, symbol: { option in
                        switch option {
                        case nil: "tray"
                        case .active: "folder"
                        case .completed: "checkmark.circle"
                        case .cancelled: "xmark.circle"
                        }
                    })
                }
            }
            if filtered.isEmpty {
                ContentUnavailableView {
                    Label("No matching projects", systemImage: "magnifyingglass")
                } actions: {
                    Button("Clear filters") { search = ""; status = nil }
                }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(filtered.prefix(visibleCount)) { project in
                        if project.id != filtered.first?.id { UfuqManagementDivider() }
                        Button { select(project) } label: {
                            ProjectListRow(role: role, needsWelcome: needsWelcome(project), project: project)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, UfuqTheme.contentSpacing)
                .ufuqGlass()
                if visibleCount < filtered.count {
                    Button { visibleCount += 10 } label: {
                        Label("Show more", systemImage: "chevron.down")
                    }.buttonStyle(WorkspaceActionStyle())
                }
            }
        }
        .onChange(of: search) { visibleCount = 10 }
        .onChange(of: status) { visibleCount = 10 }
        .onChange(of: options) { if !options.contains(status) { status = nil } }
    }
}

private struct ProjectListRow: View {
    let role: UserRole
    let needsWelcome: Bool
    let project: Project

    var body: some View {
        let unassigned = role == .coordinator && project.status == .active && project.supervisorIDs.isEmpty
        let tint = unassigned ? UfuqTheme.gold : UfuqTheme.action
        return HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: unassigned ? "person.badge.plus" : "folder")
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title).font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(unassigned ? tint : UfuqTheme.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, UfuqTheme.contentSpacing)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        if needsWelcome { return "Review placement welcome" }
        let status = project.status.rawValue.capitalized
        switch role {
        case .coordinator: return project.status == .active ? projectSupervisorSummary(project) : status
        case .student: return "\(status) · Open CLP journey"
        case .supervisor, .industryPartner:
            let count = project.studentIDs.count
            return "\(count) \(count == 1 ? "student" : "students") · \(status)"
        }
    }

    private func projectSupervisorSummary(_ project: Project) -> String {
        let names = project.supervisorIDs.compactMap { project.supervisorDisplayName(for: $0) }
        if !names.isEmpty && names.count == project.supervisorIDs.count { return names.joined(separator: ", ") }
        return project.supervisorIDs.isEmpty
            ? "Supervisor access pending"
            : "\(project.supervisorIDs.count) assigned supervisor\(project.supervisorIDs.count == 1 ? "" : "s")"
    }
}
