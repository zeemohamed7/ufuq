import SwiftUI

struct ProjectDiscussionView: View {
    @Environment(DemoSession.self) private var session
    @State private var draft = ""
    @FocusState private var composing: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    Text("Campus Companion · Noor, Ali & Dr House").font(.caption).foregroundStyle(.secondary)
                    Text("Demo conversation · Messages stay on this device for this session.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("19 Oct · Sample conversation").font(.caption2).foregroundStyle(.secondary)
                    bubble("Please include the test result and describe your individual contribution.", sender: "Dr House · 09:10", outgoing: false)
                    bubble("I added the test notes and will upload the revised reflection this morning.", sender: "Noor · 09:25", outgoing: true)
                    bubble("Thank you. We can discuss the remaining steps at the midpoint review.", sender: "Dr House · 09:30", outgoing: false)
                    ForEach(Array(session.workspaceMessages.enumerated()), id: \.offset) { index, message in
                        bubble(message, sender: "You · Local demo", outgoing: true).id(index)
                    }
                }.padding(WorkspaceStyle.inset)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.workspaceMessages.count) { _, count in
                if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(alignment: .bottom, spacing: 12) {
                    TextField("Message…", text: $draft, axis: .vertical)
                        .lineLimit(1...4).focused($composing)
                        .padding(12).background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(UfuqTheme.border) }
                    Button {
                        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !message.isEmpty else { return }
                        session.workspaceMessages.append(message)
                        draft = ""
                    } label: {
                        Image(systemName: "arrow.up").font(.headline)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Add message to demo")
                }.padding(12).background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 32))
                    .padding(.horizontal, WorkspaceStyle.inset).padding(.bottom, 8)
            }
        }
        .background { WorkspaceBackground() }.foregroundStyle(UfuqTheme.ink)
        .navigationTitle("Project discussion").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func bubble(_ text: String, sender: String, outgoing: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if outgoing { Spacer(minLength: 36) }
            else {
                Text("DH").font(.caption2).frame(width: 28, height: 28)
                    .background(UfuqTheme.surface, in: Circle()).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(sender).font(.caption.weight(.semibold))
                Text(text).font(.subheadline)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(outgoing ? UfuqTheme.onAction : UfuqTheme.ink)
            .background(outgoing ? UfuqTheme.action : UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            if !outgoing { Spacer(minLength: 0) }
        }
    }
}
