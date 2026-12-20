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
            model.project?.supervisorDisplayName(for: message.senderID) ?? model.studentNames[message.senderID]
        return [sender, message.text].compactMap { $0 }.joined(separator: ": ")
    }

    var body: some View {
        let unread = model.messages.filter {
            $0.isUnread(by: accountID, since: Date(timeIntervalSince1970: lastRead))
        }.count
        NavigationLink {
            ProjectDiscussionView(projectID: projectID, studentID: studentID)
        } label: {
            if studentID != nil && role == .supervisor {
                ProjectProgressRow(title: "Project discussion", subtitle: preview,
                                   icon: "bubble.left", tint: UfuqTheme.action,
                                   time: model.loadError == nil ? model.messages.last?.createdAt : nil,
                                   badge: model.loadError == nil ? unread : 0)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "bubble.left").font(.title3)
                        .foregroundStyle(UfuqTheme.onAction).frame(width: 48, height: 48)
                        .background(UfuqTheme.action, in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Project discussion").font(.headline)
                        Text(preview).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if model.loadError == nil, let date = model.messages.last?.createdAt {
                        VStack(alignment: .trailing, spacing: 5) {
                            Text(date, style: .time)
                                .font(.caption).foregroundStyle(.secondary)
                            if unread > 0 {
                                Text("\(unread) new").font(.caption.bold()).foregroundStyle(Color.black)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(UfuqTheme.gold, in: Capsule())
                            }
                        }
                    }
                }
                .foregroundStyle(UfuqTheme.ink)
                .multilineTextAlignment(.leading)
                .padding(16)
                .background(LinearGradient(colors: [UfuqTheme.accent.opacity(0.28), UfuqTheme.surface],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(UfuqTheme.action.opacity(0.3)) }
                .contentShape(Rectangle())
            }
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
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    var time: Date?
    var badge = 0
    var chevron = "chevron.right"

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
            Image(systemName: chevron).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading).padding(.vertical, 15).contentShape(Rectangle())
    }
}
