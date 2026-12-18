import SwiftUI
import UfuqModels

struct PublisherApplicationDetailView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var cvPreview: CVPreviewSource?
    @Bindable var store: PublisherApplicationsViewModel
    let applicationID: String
    @State private var composingOffer = false
    @State private var pendingAction: PublisherApplicationAction?
    @State private var feedback: String?
    @State private var feedbackTitle = "Application"
    @State private var activeAction: PublisherApplicationAction?

    private var application: Application? { store.applications.first { $0.id == applicationID } }

    var body: some View {
        WorkspacePage(title: "Review Application") {
            if let application {
                let listing = store.listings.first { $0.id == application.opportunityID }
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text(application.snapshot?.displayName ?? "Applicant details unavailable")
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(listing?.title ?? "Opportunity unavailable").font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        Circle().fill(application.status.indicatorColor)
                            .frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(application.status.publisherTitle).font(.subheadline.weight(.semibold))
                    }
                    if authentication.role == .supervisor, let snapshot = application.snapshot,
                       application.status != .withdrawn {
                        Text(snapshot.programme).font(.subheadline)
                        if !snapshot.skills.isEmpty {
                            Text(snapshot.skills.map(\.applicationTitle).joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let cv = snapshot.cv {
                            if cv.downloadURL != nil {
                                Button { cvPreview = CVPreviewSource(document: cv) } label: {
                                    Label(cv.fileName, systemImage: "doc.text")
                                }.buttonStyle(WorkspaceActionStyle())
                            } else {
                                Text("Submitted CV preview unavailable.").font(.footnote)
                            }
                        }
                    } else if authentication.role == .industryPartner,
                              [.submitted, .reviewing, .shortlisted, .offered, .accepted, .rejected, .declined].contains(application.status) {
                        NavigationLink {
                            PublisherApplicantProfileView(store: store, applicationID: applicationID)
                        } label: {
                            HStack(spacing: UfuqTheme.compactSpacing) {
                                Label("View applicant profile", systemImage: "person.crop.circle")
                                Spacer(minLength: UfuqTheme.compactSpacing)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            }
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(UfuqTheme.action)
                    }
                }
                if application.snapshot == nil {
                    Text("The submitted profile snapshot is unavailable. An offer requires a submitted CV.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Divider()
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Motivation").font(.headline).accessibilityAddTraits(.isHeader)
                    Text(application.motivation.isEmpty ? "No motivation recorded." : application.motivation)
                        .lineSpacing(3)
                }
                if !application.relevantExperience.isEmpty {
                    VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                        Text("Relevant Experience").font(.headline).accessibilityAddTraits(.isHeader)
                        Text(application.relevantExperience).lineSpacing(3)
                    }
                }
                if application.eligibilityConfirmed == true {
                    Label("Applicant confirmed eligibility", systemImage: "checkmark.circle")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let error = store.errorMessage {
                    Text("Refresh failed: \(error)").font(.footnote).foregroundStyle(.secondary)
                }
                if application.studentID == store.account.id {
                    Text("You cannot review your own application.").font(.subheadline).foregroundStyle(.secondary)
                } else if let listing, listing.status != .draft {
                    Divider()
                    if authentication.role == .industryPartner {
                        PrivateApplicationNoteView(applicationID: applicationID, reviewerID: store.account.id)
                            .id(applicationID + ":" + store.account.id)
                    }
                    decisionActions(application)
                }
                if let offer = application.offer { PlacementOfferTermsView(offer: offer) }
            } else {
                ContentUnavailableView("Application Unavailable", systemImage: "doc.text",
                    description: Text("Return to Applicants and refresh your records."))
            }
        }
        .refreshable { await store.load() }
        .sheet(item: $cvPreview) { source in
            CVPreviewSheet(source: source, uid: store.account.id)
        }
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
        VStack(spacing: UfuqTheme.contentSpacing) {
            if PublisherApplicationAction.startReview.canApply(to: application.status) {
                Button(actionLabel(.startReview)) { Task { await apply(.startReview, to: application) } }
                    .buttonStyle(WorkspaceActionStyle(pill: true))
                    .disabled(store.loading || store.decidingIDs.contains(applicationID))
            }
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: UfuqTheme.contentSpacing))
                : AnyLayout(HStackLayout(spacing: UfuqTheme.contentSpacing))
            layout {
                if PublisherApplicationAction.offer.canApply(to: application.status) {
                    Button(actionLabel(.offer)) { composingOffer = true }
                        .buttonStyle(WorkspaceActionStyle(primary: true))
                        .disabled(application.snapshot?.cv == nil || store.loading || store.decidingIDs.contains(applicationID))
                }
                if PublisherApplicationAction.shortlist.canApply(to: application.status) {
                    Button(actionLabel(.shortlist)) { Task { await apply(.shortlist, to: application) } }
                        .buttonStyle(WorkspaceActionStyle(pill: true))
                        .disabled(store.loading || store.decidingIDs.contains(applicationID))
                }
            }
            if PublisherApplicationAction.reject.canApply(to: application.status) {
                Button(actionLabel(.reject), role: .destructive) { pendingAction = .reject }
                    .buttonStyle(UfuqDestructiveButtonStyle())
                    .disabled(store.loading || store.decidingIDs.contains(applicationID))
                    .padding(.top, UfuqTheme.spacing)
            }
        }
    }

    private func actionLabel(_ action: PublisherApplicationAction) -> String {
        guard activeAction == action else { return action == .shortlist ? "Shortlist" : action.title }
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
