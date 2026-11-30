import SwiftUI

struct ProjectBlockerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DemoSession.self) private var session
    @State private var category = "Access / equipment"
    @State private var blocked = ""
    @State private var tried = ""
    @State private var help = ""
    @State private var saved = false
    private var valid: Bool {
        [blocked, tried, help].allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        WorkspacePage(title: "Report a blocker") {
            Text("Campus Companion · Assigned to Dr House").font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Text("Category").font(.subheadline.weight(.medium))
                Picker("Category", selection: $category) {
                    Text("Access / equipment").tag("Access / equipment")
                    Text("Project requirements").tag("Project requirements")
                    Text("Team coordination").tag("Team coordination")
                    Text("Other").tag("Other")
                }.pickerStyle(.menu).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            }
            field("What’s blocked", prompt: "Describe what is preventing progress", text: $blocked)
            field("What I tried", prompt: "Explain the steps you have already taken", text: $tried)
            field("Help needed", prompt: "Describe the support you need", text: $help)
            Text("Demo only. This saves a report for this session; it does not notify your supervisor.")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Save demo blocker") {
                guard valid else { return }
                session.workspaceBlockers.append(DemoWorkspaceBlocker(category: category, blocked: blocked, tried: tried, help: help))
                saved = true
            }.buttonStyle(WorkspaceActionStyle(primary: true)).disabled(!valid)
            Button("Back to project") { dismiss() }.buttonStyle(WorkspaceActionStyle())
        }
        .scrollDismissesKeyboard(.interactively)
        .alert("Demo blocker saved", isPresented: $saved) {
            Button("Back to project") { dismiss() }
        } message: { Text("Your report is stored for this demo session. No message was sent.") }
    }

    private func field(_ title: String, prompt: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.medium))
            TextField(prompt, text: text, axis: .vertical)
                .lineLimit(4...8).font(.subheadline).accessibilityLabel(title)
                .padding(14).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(UfuqTheme.border) }
        }
    }
}

struct DemoWorkspaceBlocker {
    let category: String
    let blocked: String
    let tried: String
    let help: String
}
