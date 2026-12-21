import SwiftUI
import UfuqModels

/// Per-account, per-project high water mark. Never persist chat content.
enum DiscussionReadState {
    static func key(projectID: String, accountID: String) -> String {
        "discussion.lastRead/\(accountID)/\(projectID)"
    }

    static func markRead(_ date: Date, projectID: String, accountID: String) {
        let key = key(projectID: projectID, accountID: accountID)
        if date.timeIntervalSince1970 > UserDefaults.standard.double(forKey: key) {
            UserDefaults.standard.set(date.timeIntervalSince1970, forKey: key)
        }
    }
}

struct ProjectDiscussionCard: View {
    let projectID: String
    var studentID: String?
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let id = authentication.account?.id, let role = authentication.role,
           role == .supervisor || role == .student {
            DiscussionPreview(projectID: projectID, accountID: id, role: role, studentID: studentID)
                .id(DiscussionReadState.key(projectID: projectID, accountID: id))
        }
    }
}

private struct DiscussionPreview: View {
    let projectID: String
    let accountID: String
    let role: UserRole
    let studentID: String?
    @State private var model = ProjectDiscussionViewModel()
    @AppStorage private var lastRead: Double

    init(projectID: String, accountID: String, role: UserRole, studentID: String?) {
        self.projectID = projectID
        self.accountID = accountID
        self.role = role
        self.studentID = studentID
        _lastRead = AppStorage(wrappedValue: 0, DiscussionReadState.key(projectID: projectID, accountID: accountID))
    }

    private var preview: String {
        if model.loadError != nil { return "Preview unavailable" }
        guard let message = model.messages.last else {
            return model.hasLoadedInitialPage ? "Start a conversation" : "Loading…"
        }
        let sender = message.senderID == accountID ? "You" :
            model.project?.supervisorDisplayName(for: message.senderID) ?? model.studentNames[message.senderID] ??
            (model.project?.industryPartnerIDs.contains(message.senderID) == true ? "Industry partner" : nil)
        return [sender, message.text].compactMap { $0 }.joined(separator: ": ")
    }

    var body: some View {
        let unread = model.messages.filter {
            $0.isUnread(by: accountID, since: Date(timeIntervalSince1970: lastRead))
        }.count
        NavigationLink {
            ProjectDiscussionView(projectID: projectID, studentID: studentID)
        } label: {
            ProjectProgressRow(title: "Project discussion", subtitle: preview,
                               icon: "bubble.left", tint: UfuqTheme.action,
                               time: model.loadError == nil ? model.messages.last?.createdAt : nil,
                               badge: model.loadError == nil ? unread : 0)
        }
        .buttonStyle(.plain)
        .task { await model.start(projectID: projectID, accountID: accountID, role: role) }
        .task(id: model.messages.first?.id) {
            // Continue past the live page only until we reach the read boundary.
            if !Task.isCancelled, !model.isLoadingOlder, model.canLoadMore, model.olderError == nil,
                  let first = model.messages.first?.createdAt, first.timeIntervalSince1970 > lastRead {
                await model.loadOlder()
            }
        }
        .onDisappear { model.stop() }
    }
}

struct ProjectProgressRow: View {
    static let textInset: CGFloat = 51
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    var time: Date?
    var badge = 0
    var chevron: String? = "chevron.right"

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon).foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(UfuqTheme.ink)
                HStack(spacing: 4) {
                    Text(subtitle).lineLimit(1)
                    if let time {
                        Text("· \(time.formatted(date: .omitted, time: .shortened))").fixedSize()
                    }
                }.font(.footnote).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if badge > 0 {
                Text("\(badge)").font(.caption.bold()).foregroundStyle(.black)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(UfuqTheme.gold, in: Capsule())
                    .accessibilityLabel("\(badge) unread")
            }
            if let chevron { Image(systemName: chevron).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true) }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, typeSize.isAccessibilitySize ? 12 : 0)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }
}
