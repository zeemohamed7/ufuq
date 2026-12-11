import SwiftUI
import UfuqModels

struct PartnerRegistrationReviewsView: View {
    @State private var requests: [IndustryPartnerRegistration] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        WorkspacePage(title: "Partner registrations") {
            Button(loading ? "Refreshing…" : "Refresh registrations") { Task { await load() } }
                .buttonStyle(WorkspaceActionStyle(pill: true)).disabled(loading)
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.footnote) }
            if !loading && error == nil && requests.isEmpty {
                ContentUnavailableView("No pending registrations", systemImage: "building.2.crop.circle")
            }
            ForEach(requests) { request in
                NavigationLink {
                    PartnerRegistrationReviewView(request: request)
                } label: {
                    UfuqCard {
                        Text(request.organizationName).font(.headline)
                        Text(request.contactName).font(.subheadline)
                        Text(request.email).font(.subheadline).foregroundStyle(.secondary)
                        Text("Submitted \(request.createdAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        }.task { await load() }.refreshable { await load() }
    }

    private func load() async {
        guard !loading else { return }
        loading = true; error = nil
        defer { loading = false }
        do { requests = try await FirebasePartnerRegistrationService().pendingRequests() }
        catch { self.error = error.localizedDescription }
    }
}

private struct PartnerRegistrationReviewView: View {
    @State var request: IndustryPartnerRegistration
    @State private var decision: Bool?
    @State private var reason = ""
    @State private var savingApproval: Bool?
    private var saving: Bool { savingApproval != nil }
    @State private var error: String?
    @State private var refreshing = false

    var body: some View {
        WorkspacePage(title: "Review registration") {
            Button(refreshing ? "Refreshing…" : "Refresh registration") { Task { await refresh() } }
                .buttonStyle(WorkspaceActionStyle(pill: true)).disabled(saving || refreshing)
            UfuqCard {
                Text(request.organizationName).font(.title2.weight(.semibold))
                Text(request.status.rawValue.capitalized).font(.subheadline.weight(.medium))
                Text(request.organizationDescription).font(.subheadline)
            }
            UfuqCard {
                Text("Contact").font(.headline)
                Text(request.contactName).font(.subheadline)
                Text(request.jobTitle).font(.subheadline)
                Text(request.email).font(.subheadline).textSelection(.enabled)
                Label(request.emailVerifiedAt == nil ? "Email not verified" : "Email verified",
                      systemImage: request.emailVerifiedAt == nil ? "envelope.badge" : "checkmark.seal")
                    .font(.caption).foregroundStyle(.secondary)
                if !request.phone.isEmpty { Text(request.phone).font(.subheadline).textSelection(.enabled) }
                if let url = URL(string: request.website), url.scheme == "https" {
                    Link(request.website, destination: url).font(.subheadline).frame(minHeight: 44)
                }
            }
            if request.status == .pending {
                Button(savingApproval == true ? "Approving…" : "Approve partner") { decision = true }
                    .buttonStyle(WorkspaceActionStyle(primary: true)).disabled(saving || refreshing || request.emailVerifiedAt == nil)
                Button(savingApproval == false ? "Rejecting…" : "Reject registration", role: .destructive) { decision = false }
                    .buttonStyle(UfuqDestructiveButtonStyle()).disabled(saving || refreshing).padding(.top, UfuqTheme.spacing)
            }
            if let reason = request.rejectionReason { Text(reason).font(.subheadline) }
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.footnote) }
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

    private func review(approve: Bool, reason: String) async {
        guard !saving else { return }
        savingApproval = approve; error = nil
        defer { savingApproval = nil }
        do { request = try await FirebasePartnerRegistrationService().review(id: request.id, expectedUpdatedAt: request.updatedAt, approve: approve, reason: reason) }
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
