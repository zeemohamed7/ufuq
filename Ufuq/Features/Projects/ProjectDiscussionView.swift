import SwiftUI
import UfuqModels

struct ProjectDiscussionView: View {
    let projectID: String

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
                if let project = viewModel.project {
                    projectHeader(project)
                }
                if let loadError = viewModel.loadError, !viewModel.messages.isEmpty {
                    inlineError(loadError, actionTitle: "Try again") {
                        Task { await retryLoading() }
                    }
                }
                conversation(proxy: proxy)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer
            }
            .background { JourneyAtmosphere() }
            .foregroundStyle(UfuqTheme.ink)
            .preferredColorScheme(.dark)
            .navigationTitle("Discussion")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: sessionKey) {
                draft = ""
                isNearBottom = true
                await viewModel.start(
                    projectID: projectID,
                    accountID: authentication.account?.id,
                    role: authentication.role
                )
            }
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
                LazyVStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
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
                        case .message(let message):
                            messageRow(message)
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
            .defaultScrollAnchor(.bottom)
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
        for message in viewModel.messages {
            if let date = message.createdAt,
               previousDate.map({ !Calendar.current.isDate($0, inSameDayAs: date) }) ?? true {
                result.append(.date(id: "date-\(Calendar.current.startOfDay(for: date).timeIntervalSince1970)",
                                    title: dateTitle(date)))
            }
            result.append(.message(message))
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
            if let project = viewModel.project, project.status != .active {
                Text("Messaging is closed for this project.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: UfuqTheme.compactSpacing) {
                TextField("Write a message…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .font(.body)
                    .padding(.horizontal, UfuqTheme.contentSpacing)
                    .padding(.vertical, 11)
                    .frame(minHeight: 48)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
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
                    .frame(width: 48, height: 48)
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

    private func projectHeader(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(project.title)
                .font(.headline)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            Text(participantSummary(project))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, UfuqTheme.spacing)
        .padding(.vertical, UfuqTheme.contentSpacing)
        .background(UfuqTheme.surface.opacity(0.72))
        .overlay(alignment: .bottom) {
            Rectangle().fill(UfuqTheme.border).frame(height: 1)
        }
    }

    private func participantSummary(_ project: Project) -> String {
        let students = Set(project.studentIDs).count
        let supervisors = Set(project.supervisorIDs).count
        let total = students + supervisors
        let participantText = "\(total) \(total == 1 ? "participant" : "participants")"
        let studentText = "\(students) \(students == 1 ? "student" : "students")"
        let supervisorText = "\(supervisors) \(supervisors == 1 ? "supervisor" : "supervisors")"
        return "\(participantText) · \(studentText) · \(supervisorText)"
    }

    @ViewBuilder
    private func messageRow(_ message: ProjectMessage) -> some View {
        let identity = identity(for: message)
        HStack(alignment: .bottom, spacing: UfuqTheme.compactSpacing) {
            if !identity.isCurrentUser {
                initialsAvatar(identity.initials, outgoing: false)
            } else {
                Spacer(minLength: 24)
            }
            VStack(alignment: identity.isCurrentUser ? .trailing : .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(identity.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(identity.roleLabel)
                        .font(.caption2)
                        .foregroundStyle(identity.isCurrentUser
                                         ? UfuqTheme.onAction.opacity(0.78) : UfuqTheme.ink.opacity(0.65))
                        .lineLimit(1)
                }
                .foregroundStyle(identity.isCurrentUser ? UfuqTheme.onAction : UfuqTheme.ink)
                Text(message.text)
                    .font(.body)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .foregroundStyle(identity.isCurrentUser ? UfuqTheme.onAction : UfuqTheme.ink)
                    .frame(maxWidth: .infinity, alignment: identity.isCurrentUser ? .trailing : .leading)
                HStack(spacing: 4) {
                    if let createdAt = message.createdAt {
                        Text(createdAt.formatted(date: .omitted, time: .shortened))
                    } else {
                        Text("Sending…")
                    }
                }
                .font(.caption2)
                .foregroundStyle(identity.isCurrentUser
                                 ? UfuqTheme.onAction.opacity(0.78) : UfuqTheme.ink.opacity(0.65))
            }
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .padding(.vertical, UfuqTheme.contentSpacing)
            .frame(maxWidth: 340, alignment: identity.isCurrentUser ? .trailing : .leading)
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .fill(identity.isCurrentUser ? UfuqTheme.action : UfuqTheme.surface)
                    .overlay {
                        if !identity.isCurrentUser {
                            RoundedRectangle(cornerRadius: 18).strokeBorder(UfuqTheme.border)
                        }
                    }
            }
            if identity.isCurrentUser {
                initialsAvatar(identity.initials, outgoing: true)
            } else {
                Spacer(minLength: 24)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(identity.name), \(identity.roleLabel), \(message.text)")
        .accessibilityValue(message.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "Sending")
    }

    private func identity(for message: ProjectMessage) -> MessageIdentity {
        guard let project = viewModel.project else {
            return MessageIdentity(name: "Project member", roleLabel: "", initials: "PM", isCurrentUser: false)
        }
        let isCurrentUser = message.senderID == authentication.account?.id
        let role: UserRole?
        if project.studentIDs.contains(message.senderID) {
            role = .student
        } else if project.supervisorIDs.contains(message.senderID) {
            role = .supervisor
        } else {
            role = nil
        }
        guard let role else {
            return MessageIdentity(name: "Former project member", roleLabel: "", initials: "FP",
                                   isCurrentUser: isCurrentUser)
        }

        let currentName = isCurrentUser ? displayableName(authentication.account?.displayName) : nil
        let resolvedName: String?
        if role == .student {
            resolvedName = currentName ?? displayableName(viewModel.studentNames[message.senderID])
        } else {
            resolvedName = currentName ?? displayableName(project.supervisorDisplayName(for: message.senderID))
        }
        let fallback = role == .student ? "Student" : "Academic supervisor"
        let name = resolvedName ?? (isCurrentUser ? "You" : fallback)
        let roleName = role == .student ? "Student" : "Academic supervisor"
        let roleLabel = isCurrentUser ? "\(roleName) · You" : roleName
        return MessageIdentity(name: name, roleLabel: roleLabel, initials: Self.initials(for: name),
                               isCurrentUser: isCurrentUser)
    }

    private func displayableName(_ value: String?) -> String? {
        guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, !name.contains("@") else { return nil }
        return name
    }

    private static func initials(for name: String) -> String {
        let parts = name.split(whereSeparator: \.isWhitespace)
        let letters = parts.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    private func initialsAvatar(_ initials: String, outgoing: Bool) -> some View {
        Text(initials)
            .font(.caption.weight(.semibold))
            .foregroundStyle(outgoing ? UfuqTheme.onAction : UfuqTheme.action)
            .frame(width: 32, height: 32)
            .background(outgoing ? UfuqTheme.accent : UfuqTheme.surface, in: Circle())
            .overlay { Circle().strokeBorder(UfuqTheme.border) }
            .accessibilityHidden(true)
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
            if await viewModel.sendDraft(draft) {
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

private struct MessageIdentity {
    let name: String
    let roleLabel: String
    let initials: String
    let isCurrentUser: Bool
}

private struct ProjectDiscussionEntry: Identifiable {
    enum Content {
        case date(String)
        case message(ProjectMessage)
    }

    let id: String
    let content: Content

    static func date(id: String, title: String) -> Self {
        Self(id: id, content: .date(title))
    }

    static func message(_ message: ProjectMessage) -> Self {
        Self(id: "message-\(message.id)", content: .message(message))
    }
}
