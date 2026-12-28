import SwiftUI
import UfuqModels

struct PublisherApplicationDetailView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AuthenticatedSession.self) private var authentication
    @Bindable var store: PublisherApplicationsViewModel
    let applicationID: String
    /// Optional: only the applicants list provides ranking. Notification links open this screen without it.
    var ranking: ApplicantRankingViewModel? = nil
    @State private var composingOffer = false
    @State private var pendingAction: PublisherApplicationAction?
    @State private var feedback: String?
    @State private var feedbackTitle = "Application"
    @State private var activeAction: PublisherApplicationAction?

    private var application: Application? { store.applications.first { $0.id == applicationID } }

    var body: some View {
        WorkspacePage(title: "Applicant Details") {
            if let application {
                let listing = store.listings.first { $0.id == application.opportunityID }
                let snapshot = application.snapshot
                DirectoryPersonSummary(name: snapshot?.displayName ?? "Applicant details unavailable") {
                    SupervisionStatusBadge(text: application.status.publisherTitle, color: application.status.indicatorColor)
                } details: {
                    DirectoryDetailRow("Opportunity", listing?.title ?? "Opportunity unavailable", symbol: "briefcase")
                    if let date = application.submittedAt {
                        Divider()
                        DirectoryDetailRow("Submitted", date.formatted(date: .abbreviated, time: .shortened), symbol: "calendar")
                    }
                    if let snapshot {
                        Divider()
                        DirectoryDetailRow("Programme", snapshot.programme, symbol: "graduationcap")
                        if !snapshot.skills.isEmpty {
                            Divider()
                            DirectoryDetailRow("Skills", snapshot.skills.map(\.applicationTitle).joined(separator: ", "), symbol: "star")
                        }
                    } else {
                        Text("The submitted profile snapshot is unavailable. An offer requires a submitted CV.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Divider()
                    DirectoryDetailRow("Motivation", application.motivation.isEmpty ? "No motivation recorded." : application.motivation,
                                       symbol: "text.alignleft")
                    if !application.relevantExperience.isEmpty {
                        Divider()
                        DirectoryDetailRow("Relevant experience", application.relevantExperience, symbol: "folder")
                    }
                    if application.eligibilityConfirmed == true {
                        Divider()
                        DirectoryDetailRow("Eligibility", "Confirmed by applicant", symbol: "checkmark.circle")
                    }
                }
                if let ranking, authentication.role == .industryPartner, application.studentID != store.account.id {
                    ApplicantMatchExplanation(
                        score: ranking.score(for: application, listings: store.listings),
                        analysing: ranking.isAnalysing)
                }
                let canReview = application.studentID != store.account.id && listing != nil && listing?.status != .draft
                let canViewProfile = [.submitted, .reviewing, .shortlisted, .offered, .accepted, .rejected, .declined]
                    .contains(application.status)
                if authentication.role == .industryPartner && (canViewProfile || canReview) {
                    VStack(spacing: 0) {
                        if canViewProfile {
                            NavigationLink {
                                PublisherApplicantProfileView(store: store, applicationID: applicationID)
                            } label: {
                                UfuqManagementRow(title: "Profile and CV", symbol: "person.crop.circle", color: UfuqTheme.action)
                            }
                            .buttonStyle(.plain)
                        }
                        if canReview {
                            if canViewProfile { UfuqManagementDivider() }
                            PrivateApplicationNoteView(applicationID: applicationID, reviewerID: store.account.id)
                                .id(applicationID + ":" + store.account.id)
                        }
                    }
                    .padding(.horizontal, UfuqTheme.contentSpacing)
                    .padding(.vertical, 4)
                    .ufuqGlass()
                }
                if let error = store.errorMessage {
                    Text("Refresh failed: \(error)").font(.footnote).foregroundStyle(.secondary)
                }
                if application.studentID == store.account.id {
                    Text("You cannot review your own application.").font(.subheadline).foregroundStyle(.secondary)
                } else if canReview {
                    decisionActions(application)
                }
                if let offer = application.offer {
                    UfuqGlassCard { PlacementOfferTermsView(offer: offer) }
                }
            } else {
                ContentUnavailableView("Application Unavailable", systemImage: "doc.text",
                    description: Text("Return to Applicants and refresh your records."))
            }
        }
        .refreshable { await store.load() }
        .sheet(isPresented: $composingOffer) {
            if let application {
                PlacementOfferComposer { offer in
                    try await store.update(application, action: .offer, offer: offer)
                } onSent: {
                    feedbackTitle = "Offer sent"
                    feedback = "The student was notified."
                }
                .id(application.id)
            }
        }
        .alert(pendingAction?.title ?? "Update application", isPresented: Binding(
            get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }
        )) {
            if let action = pendingAction, let application {
                Button(action.title, role: action == .reject ? .destructive : nil) {
                    Task { await apply(action, to: application) }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The student will see that their application was not selected and receive a notification.")
        }
        .alert(feedbackTitle, isPresented: Binding(
            get: { feedback != nil }, set: { if !$0 { feedback = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: { Text(feedback ?? "") }
    }

    @ViewBuilder
    private func decisionActions(_ application: Application) -> some View {
        let row = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: UfuqTheme.contentSpacing))
            : AnyLayout(HStackLayout(spacing: UfuqTheme.contentSpacing))
        VStack(spacing: UfuqTheme.contentSpacing) {
            if PublisherApplicationAction.startReview.canApply(to: application.status) || PublisherApplicationAction.shortlist.canApply(to: application.status) {
                row {
                    if PublisherApplicationAction.startReview.canApply(to: application.status) {
                        Button {
                            Task { await apply(.startReview, to: application) }
                        } label: {
                            Label(actionLabel(.startReview), systemImage: "doc.text.magnifyingglass")
                        }
                        .buttonStyle(DirectoryGlassButtonStyle())
                    }
                    if PublisherApplicationAction.shortlist.canApply(to: application.status) {
                        Button {
                            Task { await apply(.shortlist, to: application) }
                        } label: {
                            Label(actionLabel(.shortlist), systemImage: "star")
                        }
                        .buttonStyle(DirectoryGlassButtonStyle())
                    }
                }
            }
            row {
                if PublisherApplicationAction.offer.canApply(to: application.status) {
                    Button { composingOffer = true } label: {
                        Label(actionLabel(.offer), systemImage: "envelope")
                    }
                    .buttonStyle(UfuqPrimaryButtonStyle())
                    .disabled(application.snapshot?.cv == nil)
                }
                if PublisherApplicationAction.reject.canApply(to: application.status) {
                    Button(role: .destructive) { pendingAction = .reject } label: {
                        Label(actionLabel(.reject), systemImage: "xmark.circle")
                    }
                    .buttonStyle(UfuqDestructiveButtonStyle())
                }
            }
        }
        .disabled(store.loading || store.decidingIDs.contains(applicationID))
    }

    private func actionLabel(_ action: PublisherApplicationAction) -> String {
        guard activeAction == action else {
            switch action {
            case .startReview: return "Start review"
            case .shortlist: return "Shortlist"
            case .offer: return "Offer"
            case .reject: return "Reject"
            }
        }
        switch action {
        case .startReview: return "Updating…"
        case .offer: return "Offering…"
        case .shortlist: return "Shortlisting…"
        case .reject: return "Rejecting…"
        }
    }

    private func apply(_ action: PublisherApplicationAction, to application: Application) async {
        guard activeAction == nil else { return }
        activeAction = action
        defer { activeAction = nil }
        do {
            try await store.update(application, action: action)
            feedbackTitle = action.successTitle
            feedback = "The application status and student notification were saved."
        } catch {
            feedbackTitle = "Unable to update application"
            feedback = error.localizedDescription
        }
    }
}
