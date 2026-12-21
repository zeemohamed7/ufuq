import SwiftUI
import UfuqModels

struct ProjectDiscussionView: View {
    let projectID: String
    var studentID: String?
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var showingProgress = false
    @Environment(\.scenePhase) private var scenePhase

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composerFocused: Bool
    @State private var viewModel = ProjectDiscussionViewModel()
    @State private var draft = ""
    @State private var isNearBottom = true

    private let bottomAnchor = "project-discussion-bottom"

    private var sessionKey: String {
        "\(projectID)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")"
    }

    private var validDraft: String? {
        ProjectMessage.validatedText(draft)
    }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                Label("Visible to assigned students, supervisors and industry partners.", systemImage: "person.3")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, UfuqTheme.spacing)
                    .padding(.vertical, UfuqTheme.compactSpacing)
                if viewModel.project?.status == .active, !viewModel.accessRevoked {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        if let checkpoint = timeline.urgentCheckpoint(at: context.date) {
                            checkpointBanner(checkpoint.node, days: checkpoint.days)
                        }
                    }
                }
                if let loadError = viewModel.loadError, !viewModel.messages.isEmpty {
                    inlineError(loadError, actionTitle: "Try again") {
                        Task { await retryLoading() }
                    }
                }
                conversation(proxy: proxy)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if viewModel.canSend || viewModel.sendError != nil {
                    composer
                } else if let project = viewModel.project, project.status != .active {
                    Text("Discussion closed").font(.footnote).foregroundStyle(.secondary).padding()
                }
            }
            .background { WorkspaceBackground() }
            .foregroundStyle(UfuqTheme.ink)
            .preferredColorScheme(.dark)
            .toolbar(.hidden, for: .tabBar)
            .navigationTitle(viewModel.project?.title ?? "Project discussion")
            .task(id: viewModel.project?.id) {
                timeline = JourneyTimeline(milestones: [])
                guard let project = viewModel.project, project.status == .active,
                      let account = authentication.account, let role = authentication.role,
                      role == .student || role == .supervisor else { return }
                if let loaded = try? await FirebaseProjectService().journey(
                    project: project, uid: account.id, role: role, studentID: studentID
                ), !Task.isCancelled { timeline = loaded }
            }
            .sheet(isPresented: $showingProgress) {
                if let project = viewModel.project {
                    WorkspaceMilestonesPreview(project: project, milestones: timeline.milestones, timeline: timeline, showsProgress: true)
                }
            }
            .onChange(of: viewModel.messages.last?.createdAt) { markRead() }
            .onChange(of: scenePhase) { markRead() }
            .onChange(of: showingProgress) { markRead() }
            .navigationBarTitleDisplayMode(.inline)
            .task(id: sessionKey) {
                isNearBottom = true
                await viewModel.start(
                    projectID: projectID,
                    accountID: authentication.account?.id,
                    role: authentication.role
                )
            }
            .onChange(of: sessionKey) { draft = "" }
            .onDisappear { viewModel.stop() }
        }
    }

    @ViewBuilder
    private func conversation(proxy: ScrollViewProxy) -> some View {
        if viewModel.isLoading && viewModel.messages.isEmpty {
            ProgressView("Loading discussion…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = viewModel.loadError, viewModel.messages.isEmpty {
            VStack(spacing: UfuqTheme.contentSpacing) {
                ContentUnavailableView("Unable to Load Discussion", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
                Button("Try again") { Task { await retryLoading() } }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .padding(.horizontal, UfuqTheme.spacing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.messages.isEmpty {
            emptyState
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if viewModel.canLoadMore || viewModel.isLoadingOlder {
                        Button {
                            Task { await viewModel.loadOlder() }
                        } label: {
                            if viewModel.isLoadingOlder {
                                ProgressView("Loading earlier messages…")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            } else {
                                Label("Load earlier messages", systemImage: "arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UfuqTheme.action)
                        .disabled(viewModel.isLoadingOlder)
                    }
                    if let olderError = viewModel.olderError {
                        inlineError(olderError, actionTitle: "Retry") {
                            Task { await viewModel.loadOlder() }
                        }
                    }
                    ForEach(entries) { entry in
                        switch entry.content {
                        case .date(let title):
                            dateSeparator(title)
                        case .message(let message, let first, let last):
                            messageRow(message, first: first, last: last)
                        }
                    }
                    if let namesError = viewModel.namesError {
                        inlineError(namesError, actionTitle: "Retry") {
                            viewModel.retryParticipantNames()
                        }
                    }
                    Color.clear.frame(height: 1).id(bottomAnchor)
                }
                .padding(.horizontal, UfuqTheme.spacing)
                .padding(.vertical, UfuqTheme.contentSpacing)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.top, for: .alignment)
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { old, new in
                if new < old && isNearBottom { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY < 140
            } action: { _, nearBottom in
                isNearBottom = nearBottom
            }
            .onChange(of: viewModel.latestMessageID) { oldID, newID in
                guard newID != nil else { return }
                let isOwnMessage = viewModel.latestSenderID == authentication.account?.id
                guard oldID == nil || isNearBottom || isOwnMessage else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
            }
        }
    }

    private var entries: [ProjectDiscussionEntry] {
        var result: [ProjectDiscussionEntry] = []
        var previousDate: Date?
        let messages = viewModel.messages
        for (index, message) in messages.enumerated() {
            if let date = message.createdAt,
               previousDate.map({ !Calendar.current.isDate($0, inSameDayAs: date) }) ?? true {
                result.append(.date(id: "date-\(Calendar.current.startOfDay(for: date).timeIntervalSince1970)",
                                    title: dateTitle(date)))
            }
            let first = index == 0 || !message.continues(messages[index - 1])
            let last = index == messages.count - 1 || !messages[index + 1].continues(message)
            result.append(ProjectDiscussionEntry(id: "message-" + message.id, content: .message(message, first, last)))
            if let date = message.createdAt { previousDate = date }
        }
        return result
    }

    private var emptyState: some View {
        VStack(spacing: UfuqTheme.contentSpacing) {
            Image("JourneyOrbit")
                .resizable()
                .scaledToFit()
                .frame(width: 82, height: 82)
                .accessibilityHidden(true)
            Text("No messages yet")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Start a conversation with your project team.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(UfuqTheme.spacing)
        .frame(maxWidth: 340)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if let sendError = viewModel.sendError {
                HStack(alignment: .firstTextBaseline, spacing: UfuqTheme.compactSpacing) {
                    Text(sendError)
                        .font(.footnote)
                        .foregroundStyle(UfuqTheme.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Retry") {
                        Task {
                            let text = viewModel.failedText
                            if await viewModel.retryFailedMessage(), validDraft == text {
                                draft = ""
                            }
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                    .disabled(viewModel.isSending)
                }
            }
            HStack(alignment: .bottom, spacing: UfuqTheme.compactSpacing) {
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .font(.body)
                    .padding(.horizontal, UfuqTheme.contentSpacing)
                    .padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 22))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22)
                            .strokeBorder(UfuqTheme.border)
                    }
                    .accessibilityLabel("Message")
                    .accessibilityHint("Messages can be up to \(ProjectMessage.maximumLength) characters.")

                Button(action: sendDraft) {
                    Group {
                        if viewModel.isSending {
                            ProgressView().tint(UfuqTheme.onAction)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.headline.weight(.bold))
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .foregroundStyle(UfuqTheme.onAction)
                    .background(UfuqTheme.action, in: Circle())
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .opacity(canSubmit ? 1 : 0.48)
                .accessibilityLabel(viewModel.isSending ? "Sending message" : "Send message")
            }
            if draft.count > 1_800 {
                Text("\(draft.count) / \(ProjectMessage.maximumLength)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(draft.count > ProjectMessage.maximumLength
                                     ? UfuqTheme.destructive : UfuqTheme.ink.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityLabel("\(draft.count) of \(ProjectMessage.maximumLength) characters")
            }
        }
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .padding(.top, UfuqTheme.contentSpacing)
        .padding(.bottom, UfuqTheme.compactSpacing)
        .background(UfuqTheme.background.opacity(0.98))
        .overlay(alignment: .top) {
            Rectangle().fill(UfuqTheme.border).frame(height: 1)
        }
    }

    private var canSubmit: Bool {
        guard let validDraft else { return false }
        return validDraft.count <= ProjectMessage.maximumLength &&
            viewModel.canSend && !viewModel.isSending && !viewModel.isLoading
    }

    private func markRead() {
        guard scenePhase == .active, !showingProgress, !viewModel.accessRevoked,
              let account = authentication.account, viewModel.project?.id == projectID,
              let latest = viewModel.messages.last?.createdAt else { return }
        DiscussionReadState.markRead(latest, projectID: projectID, accountID: account.id)
    }

    private func checkpointBanner(_ node: JourneyTimeline.Node, days: Int) -> some View {
        let tint = days < 0 ? UfuqTheme.destructive : UfuqTheme.gold
        let status = days < 0 ? "Overdue" : days == 0 ? "Due today" : days == 1 ? "Due tomorrow" : "Due in \(days) days"
        return Button {
            composerFocused = false
            showingProgress = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "pin.fill")
                Text(node.title ?? node.stage.workspaceTitle).foregroundStyle(UfuqTheme.ink).lineLimit(2)
                Spacer(minLength: 4)
                Text(status).bold()
                Image(systemName: "chevron.right").font(.caption)
            }
            .font(.subheadline).foregroundStyle(tint)
            .padding(.horizontal, 16).frame(minHeight: 46)
            .background(tint.opacity(0.1))
        }
        .buttonStyle(.plain).accessibilityHint("View milestone progress")
    }

    private func messageRow(_ message: ProjectMessage, first: Bool, last: Bool) -> some View {
        let own = message.senderID == authentication.account?.id
        let supervisor = viewModel.project?.supervisorIDs.contains(message.senderID) == true
        let partner = viewModel.project?.industryPartnerIDs.contains(message.senderID) == true
        let role = supervisor ? "Supervisor" : viewModel.project?.studentIDs.contains(message.senderID) == true ? "Student" : partner ? "Industry partner" : "Former member"
        let name = supervisor ? viewModel.project?.supervisorDisplayName(for: message.senderID) : viewModel.studentNames[message.senderID]
        return VStack(alignment: own ? .trailing : .leading, spacing: 4) {
            if first && !own {
                Text(name.map { "\($0) · \(role)" } ?? role)
                    .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
            }
            Text(message.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(own ? UfuqTheme.onAction : UfuqTheme.ink)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(own ? UfuqTheme.action : UfuqTheme.surface, in: UnevenRoundedRectangle(
                    topLeadingRadius: !own && !first ? 5 : 18,
                    bottomLeadingRadius: own ? 18 : 5,
                    bottomTrailingRadius: own ? 5 : 18,
                    topTrailingRadius: own && !first ? 5 : 18))
            if last {
                Text(message.createdAt?.formatted(date: .omitted, time: .shortened) ?? "Sending…")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.top, first ? 8 : 0)
        .padding(own ? .leading : .trailing, 44)
        .frame(maxWidth: .infinity, alignment: own ? .trailing : .leading)
        .accessibilityElement(children: .combine)
    }

    private func dateSeparator(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .padding(.vertical, 6)
            .background(UfuqTheme.surface.opacity(0.82), in: Capsule())
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Messages from \(title)")
    }

    private func inlineError(_ message: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(UfuqTheme.destructive)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(actionTitle, action: action)
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(.horizontal, UfuqTheme.spacing)
        .padding(.vertical, UfuqTheme.compactSpacing)
        .background(UfuqTheme.surface)
    }

    private func dateTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func sendDraft() {
        Task {
            let submitted = draft
            if await viewModel.sendDraft(submitted), draft == submitted {
                draft = ""
                composerFocused = true
            }
        }
    }

    private func retryLoading() async {
        await viewModel.start(
            projectID: projectID,
            accountID: authentication.account?.id,
            role: authentication.role
        )
    }
}

private struct ProjectDiscussionEntry: Identifiable {
    enum Content {
        case date(String)
        case message(ProjectMessage, Bool, Bool)
    }

    let id: String
    let content: Content

    static func date(id: String, title: String) -> Self {
        Self(id: id, content: .date(title))
    }

}
