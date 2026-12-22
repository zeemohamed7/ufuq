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
                                 value: String(active), color: .green)
            UfuqDashboardKPICard(title: "Inactive", symbol: "pause.circle",
                                 value: String(total - active), color: .orange)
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
        HStack(spacing: UfuqTheme.contentSpacing) {
            Text(String(name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)).uppercased())
                .font(.headline.bold())
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 52, height: 52)
                .background(UfuqTheme.action.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                DirectoryStatusBadge(title: "Account \(status.rawValue)", tone: tone)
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
                Text(label).font(.caption).foregroundStyle(.secondary)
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
