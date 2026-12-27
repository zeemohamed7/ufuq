import FirebaseFirestore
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
    var tile = false
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let id = authentication.account?.id, let role = authentication.role,
           role == .supervisor || role == .student || role == .industryPartner {
            DiscussionPreview(projectID: projectID, accountID: id, role: role, studentID: studentID, tile: tile)
                .id(DiscussionReadState.key(projectID: projectID, accountID: id))
        }
    }
}

private struct DiscussionPreview: View {
    let projectID: String
    let accountID: String
    let role: UserRole
    let studentID: String?
    let tile: Bool
    @State private var model = ProjectDiscussionViewModel()
    @State private var readPosition: MessageReadPosition?
    @State private var markerLoaded = false
    @State private var markerError = false
    @State private var markerListener: ListenerRegistration?

    init(projectID: String, accountID: String, role: UserRole, studentID: String?, tile: Bool) {
        self.projectID = projectID
        self.accountID = accountID
        self.role = role
        self.studentID = studentID
        self.tile = tile
    }

    private var preview: String {
        if model.loadError != nil || markerError { return "Preview unavailable" }
        if !markerLoaded { return "Loading…" }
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
            $0.isUnread(by: accountID, after: readPosition)
        }.count
        NavigationLink {
            ProjectDiscussionView(projectID: projectID, studentID: studentID)
        } label: {
            if tile {
                WorkspaceActionTile(title: "Project discussion", icon: "bubble.left", tint: UfuqTheme.action,
                                    badge: model.loadError == nil && markerLoaded && !markerError ? unread : 0)
            } else {
                ProjectProgressRow(title: "Project discussion", subtitle: preview,
                                   icon: "bubble.left", tint: UfuqTheme.action,
                                   time: model.loadError == nil ? model.messages.last?.createdAt : nil,
                                   badge: model.loadError == nil && markerLoaded && !markerError ? unread : 0)
            }
        }
        .buttonStyle(.plain)
        .task {
            observeReadPosition()
            await model.start(projectID: projectID, accountID: accountID, role: role)
        }
        .task(id: "\(model.messages.first?.id ?? "")/\(markerLoaded)/\(readPosition?.messageID ?? "")") {
            // Continue past the live page only until we reach the read boundary.
            if !Task.isCancelled, markerLoaded, !markerError, !model.isLoadingOlder,
               model.canLoadMore, model.olderError == nil,
               let first = model.messages.first, let date = first.createdAt,
               readPosition.map({ MessageReadPosition(createdAt: date, messageID: first.id) > $0 }) ?? true {
                await model.loadOlder()
            }
        }
        .onDisappear { markerListener?.remove(); markerListener = nil; model.stop() }
    }

    private func observeReadPosition() {
        markerListener?.remove()
        markerLoaded = false
        markerError = false
        markerListener = ChatConversationID.project(projectID).readState(uid: accountID)
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                Task { @MainActor in
                    guard error == nil, let snapshot else {
                        markerError = true
                        return
                    }
                    guard !snapshot.metadata.isFromCache else { return }
                    do {
                        readPosition = try FirebaseChatReadService.position(snapshot)
                        markerLoaded = true
                        markerError = false
                    } catch {
                        markerError = true
                    }
                }
            }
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
                }.font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if badge > 0 {
                Text("\(badge)").font(.caption.bold()).foregroundStyle(UfuqTheme.onAction)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(UfuqTheme.gold, in: Capsule())
                    .accessibilityLabel("\(badge) unread")
            }
            if let chevron { Image(systemName: chevron).font(.caption).foregroundStyle(UfuqTheme.secondaryText).accessibilityHidden(true) }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, typeSize.isAccessibilitySize ? 12 : 0)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }
}
