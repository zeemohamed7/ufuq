import SwiftUI
import UfuqModels

struct PublisherApplicationDetailView: View {
    @Bindable var store: PublisherApplicationsViewModel
    let applicationID: String
    @State private var cvPreview: CVPreviewSource?
    @State private var pendingAction: PublisherApplicationAction?
    @State private var feedback: String?
    @State private var feedbackTitle = "Application"
    @State private var activeAction: PublisherApplicationAction?

    private var application: Application? { store.applications.first { $0.id == applicationID } }

    var body: some View {
        WorkspacePage(title: "Review application") {
            if let application {
                let listing = store.listings.first { $0.id == application.opportunityID }
                UfuqCard {
                    Text(application.snapshot?.displayName ?? "Applicant details unavailable").font(.title2.weight(.semibold))
                    Text(listing?.title ?? "Opportunity unavailable").font(.headline)
                    Text(application.status.publisherTitle).font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                    if let date = application.submittedAt {
                        Text("Submitted \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Updated \(application.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                    if [.submitted, .reviewing, .shortlisted, .offered, .accepted, .rejected, .declined].contains(application.status) {
                        NavigationLink {
                            PublisherApplicantProfileView(store: store, applicationID: applicationID)
                        } label: {
                            Label("View applicant profile", systemImage: "person.crop.circle")
                        }
                        .buttonStyle(WorkspaceActionStyle())
                    }
                }
                if application.snapshot == nil {
                    Text("The submitted profile snapshot is unavailable. An offer requires a submitted CV.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                UfuqCard {
                    Text("Motivation").font(.headline)
                    Text(application.motivation.isEmpty ? "No motivation recorded." : application.motivation).font(.subheadline)
                    if !application.relevantExperience.isEmpty {
                        Text("Relevant experience").font(.headline)
                        Text(application.relevantExperience).font(.subheadline)
                    }
                    if application.eligibilityConfirmed == true {
                        Label("Applicant confirmed eligibility", systemImage: "checkmark.circle").font(.subheadline)
                    }
                }
                if let error = store.errorMessage {
                    Text("Refresh failed: \(error)").font(.footnote).foregroundStyle(.secondary)
                }
                if application.studentID == store.account.id {
                    Text("You cannot review your own application.").font(.subheadline).foregroundStyle(.secondary)
                } else if let listing, listing.status != .draft {
                    PrivateApplicationNoteView(applicationID: applicationID, reviewerID: store.account.id)
                        .id(applicationID + ":" + store.account.id)
                    decisionActions(application)
                }
                if application.status == .offered {
                    Text("The student has an offer. Project assignment follows their acceptance.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView("Application unavailable", systemImage: "doc.text",
                    description: Text("Return to Applicants and refresh your records."))
            }
        }
        .refreshable { await store.load() }
        .sheet(item: $cvPreview) { source in
            CVPreviewSheet(source: source, uid: store.account.id)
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
            Text(pendingAction == .offer
                ? "The student will receive an offer and a notification. They must still accept the offer."
                : "The student will see that their application was not selected and receive a notification.")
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
            if PublisherApplicationAction.offer.canApply(to: application.status) {
                Button(actionLabel(.offer)) { pendingAction = .offer }
                    .buttonStyle(WorkspaceActionStyle(primary: true))
                    .disabled(application.snapshot?.cv == nil || store.loading || store.decidingIDs.contains(applicationID))
            }
            if PublisherApplicationAction.shortlist.canApply(to: application.status) {
                Button(actionLabel(.shortlist)) { Task { await apply(.shortlist, to: application) } }
                    .buttonStyle(WorkspaceActionStyle(pill: true))
                    .disabled(store.loading || store.decidingIDs.contains(applicationID))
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
        guard activeAction == action else { return action.title }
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
