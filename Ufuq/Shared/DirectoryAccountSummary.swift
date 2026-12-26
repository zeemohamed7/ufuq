import SwiftUI
import UfuqModels

struct DirectoryAccountMetrics: View {
    let total: Int
    let active: Int

    var body: some View {
        UfuqDashboardKPIGrid {
            UfuqDashboardKPICard(title: "Total", symbol: "person.3",
                                 value: String(total), color: UfuqTheme.action)
            UfuqDashboardKPICard(title: "Active", symbol: "checkmark.circle",
                                 value: String(active), color: UfuqTheme.success)
            UfuqDashboardKPICard(title: "Inactive", symbol: "pause.circle",
                                 value: String(total - active), color: .gray)
        }
    }
}

struct DirectoryStatusBadge: View {
    let title: String
    let tone: SupervisionTone
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SupervisionStatusBadge(text: title, color: SupervisionToneStyle.color(for: tone, colorScheme: scheme))
    }
}

struct DirectoryAccountSummary<Details: View>: View {
    let name: String
    let status: AccountStatus
    @ViewBuilder let details: () -> Details

    private var tone: SupervisionTone {
        switch status {
        case .active: .approved
        case .pending: .review
        case .suspended: .attention
        }
    }

    var body: some View {
        DirectoryPersonSummary(name: name) {
            DirectoryStatusBadge(title: "Account \(status.rawValue)", tone: tone)
        } details: {
            details()
        }
    }
}

struct DirectoryPersonSummary<Badge: View, Details: View>: View {
    let name: String
    var avatarURL: URL? = nil
    @ViewBuilder let badge: () -> Badge
    @ViewBuilder let details: () -> Details

    var body: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            AsyncImage(url: avatarURL?.scheme == "https" ? avatarURL : nil) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    let initials = String(name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first))
                    ZStack {
                        Circle().fill(UfuqTheme.action.opacity(0.15))
                        if initials.isEmpty {
                            Image(systemName: "person.fill")
                        } else {
                            Text(initials.uppercased()).font(.headline.bold())
                        }
                    }
                    .foregroundStyle(UfuqTheme.action)
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                badge()
            }
        }
        UfuqGlassCard { details() }
    }
}

struct DirectoryDetailRow: View {
    let label: String
    let text: String
    let symbol: String

    init(_ label: String, _ text: String, symbol: String) {
        self.label = label
        self.text = text
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: symbol)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                Text(text).font(.subheadline.weight(.medium)).textSelection(.enabled)
            }
        }
    }
}

struct DirectoryActionRow: View {
    let title: String
    let symbol: String

    var body: some View {
        UfuqManagementRow(title: title, symbol: symbol, color: UfuqTheme.action)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .ufuqGlass()
    }
}

struct DirectoryAccessButton: View {
    let active: Bool
    let saving: Bool
    let title: String
    let confirm: () -> Void

    var body: some View {
        let button = Button(action: confirm) {
            Label(saving ? "Updating access…" : title,
                  systemImage: active ? "exclamationmark.triangle.fill" : "arrow.counterclockwise")
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        Group {
            if active {
                button.buttonStyle(UfuqDestructiveButtonStyle())
            } else {
                button.buttonStyle(UfuqPrimaryButtonStyle())
            }
        }
        .disabled(saving)
    }
}

struct DirectoryGlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(UfuqTheme.action)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .padding(.vertical, UfuqTheme.compactSpacing)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
            .ufuqGlass(radius: 16, tint: UfuqTheme.accent.opacity(0.12), interactive: enabled)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
    }
}

struct DirectoryEmailButton: View {
    let address: String
    let title: String

    init(entry: AcademicDirectoryEntry) {
        self.init(address: entry.email, title: entry.role == .student ? "Email student" : "Email supervisor")
    }

    init(address: String, title: String) {
        self.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = title
    }

    @Environment(\.openURL) private var openURL
    @State private var choosing = false
    @State private var mailUnavailable = false
    @State private var clients: [EmailRecipient.Client] = []

    var body: some View {
        if let recipient = EmailRecipient(address) {
            Button {
                clients = EmailRecipient.Client.allCases.filter { client in
                    guard let url = recipient.composeURL(for: client) else { return false }
                    return UIApplication.shared.canOpenURL(url)
                }
                if clients.isEmpty {
                    UIPasteboard.general.string = recipient.address
                    mailUnavailable = true
                } else {
                    choosing = true
                }
            } label: {
                Label(title, systemImage: "envelope")
            }
            .buttonStyle(DirectoryGlassButtonStyle())
            .confirmationDialog("Choose an email app", isPresented: $choosing, titleVisibility: .visible) {
                ForEach(clients, id: \.self) { client in
                    Button(client.rawValue) {
                        UIPasteboard.general.string = recipient.address
                        guard let url = recipient.composeURL(for: client) else { mailUnavailable = true; return }
                        openURL(url) { opened in
                            if !opened { mailUnavailable = true }
                        }
                    }
                }
                Button("Copy email address only") { UIPasteboard.general.string = recipient.address }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The address will also be copied to your clipboard.")
            }
            .alert("Email address copied", isPresented: $mailUnavailable) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Couldn’t open an email app. Paste the address into a new message.")
            }
        }
    }
}

struct DirectoryStudentProfileRows<Attachment: View>: View {
    let profile: StudentProfile
    @ViewBuilder let attachment: () -> Attachment

    var body: some View {
        if !profile.introduction.isEmpty {
            DirectoryDetailRow("About", profile.introduction, symbol: "person")
            Divider()
        }
        if !profile.skills.isEmpty {
            DirectoryDetailRow("Skills", profile.skills.map(\.applicationTitle).joined(separator: ", "), symbol: "star")
            Divider()
        }
        if !profile.interests.isEmpty {
            DirectoryDetailRow("Interests", profile.interests.joined(separator: ", "), symbol: "heart")
            Divider()
        }
        if let goal = profile.developmentGoal {
            DirectoryDetailRow("Development goal", goal.applicationTitle, symbol: "target")
            Divider()
        }
        profileLink("LinkedIn", profile.linkedInURL, .linkedIn)
        Divider()
        profileLink("GitHub", profile.githubURL, .github)
        Divider()
        attachment()
    }

    @ViewBuilder private func profileLink(_ label: String, _ raw: String?, _ kind: ProfileLinkKind) -> some View {
        if let clean = ProfileLink.normalized(raw ?? "", kind: kind), let url = URL(string: clean) {
            Link(destination: url) {
                Label(label, systemImage: "arrow.up.right.square").frame(minHeight: 44)
            }
        } else {
            DirectoryDetailRow(label, "Not added", symbol: "link")
        }
    }
}
