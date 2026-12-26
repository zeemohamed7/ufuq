import SwiftUI
import UIKit
import UfuqModels

struct PartnerRegistrationList: View {
    let requests: [IndustryPartnerRegistration]
    @Binding var visibleCount: Int

    var body: some View {
        VStack(spacing: UfuqTheme.compactSpacing) {
            VStack(spacing: 0) {
                ForEach(Array(requests.prefix(visibleCount))) { request in
                    NavigationLink {
                        PartnerRegistrationReviewView(request: request)
                    } label: {
                        RegistrationListRow(request: request)
                    }
                    .buttonStyle(.plain)

                    if request.id != requests.prefix(visibleCount).last?.id {
                        Divider().padding(.leading, 48)
                    }
                }
            }
            .padding(8)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(UfuqTheme.border, lineWidth: 1)
            }
            UfuqPaginationControl(visibleCount: $visibleCount, total: requests.count, pageSize: 10)
        }
    }
}

struct PartnerRegistrationReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @State var request: IndustryPartnerRegistration
    @State private var decision: Bool?
    @State private var reason = ""
    @State private var savingApproval: Bool?
    private var saving: Bool { savingApproval != nil }
    @State private var error: String?
    @State private var refreshing = false

    var body: some View {
        WorkspacePage(title: "") {
            VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                registrationHeader

                VStack(alignment: .leading, spacing: 8) {
                    sectionHeading("CONTACT")
                    RegistrationDetailsCard {
                        RegistrationInfoRow(title: "Name", value: request.contactName, symbol: "person")
                        Divider().padding(.leading, 48)
                        RegistrationInfoRow(title: "Email", value: request.email, symbol: "envelope")
                    }
                    DirectoryEmailButton(address: request.email, title: "Email contact")
                }

                VStack(alignment: .leading, spacing: 8) {
                    sectionHeading("COMPANY")
                    RegistrationDetailsCard {
                        RegistrationInfoRow(title: "Job title", value: request.jobTitle, symbol: "briefcase")
                        Divider().padding(.leading, 48)
                        RegistrationInfoRow(
                            title: "Organisation details",
                            value: request.organizationDescription,
                            symbol: "building.2",
                            copyable: false
                        )
                        if !request.phone.isEmpty {
                            Divider().padding(.leading, 48)
                            RegistrationInfoRow(title: "Phone", value: request.phone, symbol: "phone")
                        }
                        if !request.website.isEmpty {
                            Divider().padding(.leading, 48)
                            RegistrationInfoRow(title: "Website", value: request.website, symbol: "link")
                        }
                    }
                }

                if request.status == .pending {
                    Label(
                        request.emailVerifiedAt == nil
                            ? "Verify this email before approving the registration."
                            : "Approval activates access to the industry partner workspace.",
                        systemImage: "info.circle"
                    )
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(UfuqTheme.action.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(UfuqTheme.border, lineWidth: 1)
                    }
                }

                if let reason = request.rejectionReason {
                    VStack(alignment: .leading, spacing: 6) {
                        sectionHeading("DECLINE REASON")
                        Text(reason).font(.subheadline)
                    }
                }

                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(UfuqTheme.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if request.status == .pending {
                reviewActions
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back to industry partners")
            }
        }
        .task { await refresh() }
        .refreshable { await refresh() }
        .alert(decision == true ? "Approve partner?" : "Reject registration?", isPresented: Binding(
            get: { decision != nil }, set: { if !$0 { decision = nil } }
        )) {
            if let approved = decision {
                if !approved { TextField("Reason for rejection", text: $reason) }
                Button(approved ? "Approve" : "Reject", role: approved ? nil : .destructive) {
                    let reviewReason = reason
                    Task { await review(approve: approved, reason: reviewReason) }
                }.disabled(!approved && reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(decision == true ? "Activate this industry partner account?" : "The applicant will see your reason.")
        }
    }

    private var registrationHeader: some View {
        HStack(spacing: 12) {
            RegistrationAvatar(name: request.organizationName, size: 50)
            VStack(alignment: .leading, spacing: 5) {
                Text(request.organizationName)
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text("\(statusTitle) · Submitted \(request.createdAt.formatted(.relative(presentation: .named)))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(statusColor)
                        .lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
    }

    private var statusTitle: String {
        switch request.status {
        case .pending: "Pending"
        case .approved: "Approved"
        case .rejected: "Declined"
        }
    }

    private var statusColor: Color {
        switch request.status {
        case .pending: UfuqTheme.gold
        case .approved: UfuqTheme.success
        case .rejected: UfuqTheme.destructive
        }
    }

    private var reviewActions: some View {
        VStack(spacing: 12) {
            Button {
                decision = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                    Text(savingApproval == true ? "Approving…" : "Approve partner")
                    if savingApproval == true {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(ApprovalActionButtonStyle())
            .disabled(saving || refreshing || request.emailVerifiedAt == nil)

            Button {
                reason = ""
                decision = false
            } label: {
                Text(savingApproval == false ? "Declining…" : "Decline")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.destructive)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(saving || refreshing)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, UfuqTheme.spacing)
        .padding(.top, 12)
        .padding(.bottom, UfuqTheme.contentSpacing)
        .background(UfuqTheme.background)
        .overlay(alignment: .top) {
            Rectangle().fill(UfuqTheme.border).frame(height: 1)
        }
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.bold))
            .tracking(0.8)
            .foregroundStyle(UfuqTheme.secondaryText)
    }

    private func review(approve: Bool, reason: String) async {
        guard !saving else { return }
        savingApproval = approve; error = nil
        defer { savingApproval = nil }
        do {
            request = try await FirebasePartnerRegistrationService().review(id: request.id, expectedUpdatedAt: request.updatedAt, approve: approve, reason: reason)
            CoordinatorRefreshCenter.shared.notifyDataDidChange()
        }
        catch { self.error = error.localizedDescription }
    }

    private func refresh() async {
        guard !saving, !refreshing else { return }
        refreshing = true; error = nil
        defer { refreshing = false }
        do { request = try await FirebasePartnerRegistrationService().getRegistration(id: request.id) }
        catch { self.error = error.localizedDescription }
    }
}

private struct ApprovalActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(UfuqTheme.onAction)
            .background(UfuqTheme.action, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1) : 0.5)
    }
}

private struct RegistrationListRow: View {
    let request: IndustryPartnerRegistration

    var body: some View {
        HStack(spacing: 12) {
            RegistrationAvatar(name: request.organizationName, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(request.organizationName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(request.contactName) · \(request.email)")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(request.createdAt.formatted(.relative(presentation: .named)))
                .font(.caption2)
                .foregroundStyle(UfuqTheme.secondaryText)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UfuqTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct RegistrationAvatar: View {
    let name: String
    var size: CGFloat

    private var initials: String {
        let characters = name.split(whereSeparator: { $0.isWhitespace })
            .prefix(2)
            .compactMap(\.first)
        return characters.isEmpty ? "?" : String(characters).uppercased()
    }

    var body: some View {
        Text(initials)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(UfuqTheme.action)
            .frame(width: size, height: size)
            .background(UfuqTheme.action.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

private struct RegistrationDetailsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .padding(6)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
    }
}

private struct RegistrationInfoRow: View {
    let title: String
    let value: String
    let symbol: String
    var copyable = true

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 32, height: 32)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
                Text(value)
                    .font(.subheadline)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if copyable {
                Button {
                    UIPasteboard.general.string = value
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy \(title)")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
    }
}
