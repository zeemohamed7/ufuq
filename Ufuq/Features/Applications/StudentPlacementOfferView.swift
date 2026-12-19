import FirebaseFirestore
import SwiftUI
import UfuqModels

struct StudentPlacementOfferView: View {
    let store: LiveApplications
    let application: Application
    let offer: PlacementOffer
    @State private var pending: ApplicationStatus?
    @State private var responding: ApplicationStatus?
    @State private var feedback: Feedback?

    private struct Feedback: Identifiable {
        let title: String
        let message: String
        var id: String { title }
    }

    private var opportunity: Opportunity? {
        store.opportunities.first { $0.id == application.opportunityID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    if let title = opportunity?.title {
                        Text(title)
                            .font(application.status == .accepted ? .title.bold() : .title2.bold())
                            .accessibilityAddTraits(.isHeader)
                    }
                    if application.status == .accepted {
                        Label {
                            Text("Accepted")
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(application.status.indicatorColor)
                        }
                        .font(.subheadline.weight(.semibold))
                    } else {
                        Text(application.status.applicationTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.action)
                    }
                }
                Spacer(minLength: 0)
                NavigationLink {
                    ApplicationStatusView(store: store, applicationID: application.id, showsOffer: false)
                } label: {
                    Label("View application", systemImage: "doc.text")
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(UfuqTheme.surface, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(UfuqTheme.action)
                .accessibilityLabel("View application")
            }
            if application.status == .accepted {
                AcceptedOfferLetter(offer: offer, opportunity: opportunity)
                AcceptedOfferWorkspace(application: application)
            } else {
                PlacementOfferTermsView(offer: offer)
            }
            if application.status == .offered {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    if context.date < offer.responseDeadline {
                        if store.applications.contains(where: { $0.id != application.id && $0.status == .accepted }) {
                            Text("You’ve already accepted a placement offer.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            Button(responding == .accepted ? "Accepting…" : "Accept offer") { pending = .accepted }
                                .buttonStyle(WorkspaceActionStyle(primary: true))
                                .disabled(responding != nil)
                        }
                        Button(responding == .declined ? "Declining…" : "Decline offer", role: .destructive) {
                            pending = .declined
                        }
                        .buttonStyle(UfuqDestructiveButtonStyle())
                        .disabled(responding != nil)
                    } else {
                        Text("Response deadline passed").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .alert(pending == .accepted ? "Accept this offer?" : "Decline this offer?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        )) {
            if let pending {
                Button(pending == .accepted ? "Accept offer" : "Decline offer",
                       role: pending == .declined ? .destructive : nil) {
                    respond(pending)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(item: $feedback) { feedback in
            Alert(title: Text(feedback.title), message: Text(feedback.message), dismissButton: .default(Text("OK")))
        }
    }

    private func respond(_ response: ApplicationStatus) {
        guard responding == nil else { return }
        responding = response
        Task {
            defer { responding = nil }
            do {
                try await store.respond(to: application, accept: response == .accepted)
                if response == .declined {
                    feedback = Feedback(title: "Offer declined", message: "You can find this application in History.")
                }
            } catch {
                feedback = Feedback(title: "Unable to respond", message: error.localizedDescription)
            }
        }
    }
}

private struct AcceptedOfferLetter: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let offer: PlacementOffer
    let opportunity: Opportunity?

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                Text("Offer Terms").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(offer.terms).lineSpacing(3)

                if let opportunity {
                    Divider()
                    postingDetails(opportunity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(UfuqTheme.spacing)
            .background(
                reduceTransparency ? UfuqTheme.surface : Color.clear,
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(UfuqTheme.action)
                    .frame(width: 3)
                    .padding(.vertical, UfuqTheme.compactSpacing)
                    .padding(.leading, UfuqTheme.compactSpacing)
                    .accessibilityHidden(true)
            }
            .glassEffect(
                reduceTransparency ? .identity : .regular,
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )

            if let description = opportunity?.description, !description.isEmpty {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Role Overview").font(.headline).accessibilityAddTraits(.isHeader)
                    Text(description).font(.subheadline).lineSpacing(3)
                }
            }
        }
    }

    private func postingDetails(_ opportunity: Opportunity) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Placement Details").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if !opportunity.organizationName.isEmpty {
                Label(opportunity.organizationName, systemImage: "building.2")
            }
            Label([opportunity.arrangement.rawValue.capitalized, opportunity.location]
                .filter { !$0.isEmpty }.joined(separator: " · "), systemImage: "location")
            if let start = opportunity.startDate, let end = opportunity.endDate {
                Label("\(start.formatted(date: .abbreviated, time: .omitted)) – \(end.formatted(date: .abbreviated, time: .omitted))",
                      systemImage: "calendar")
            } else if let start = opportunity.startDate {
                Label("Starts \(start.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
            } else if let end = opportunity.endDate {
                Label("Ends \(end.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
            }
        }
        .font(.subheadline)
    }
}

private struct AcceptedOfferWorkspace: View {
    let application: Application
    @State private var project: Project?
    var body: some View {
        Group {
            if let project {
                NavigationLink {
                    JourneyMilestonesView(project: project)
                } label: {
                    Label("Open onboarding", systemImage: "arrow.right")
                }
                .buttonStyle(WorkspaceActionStyle(primary: true))
            }
        }
        .task(id: application.id) {
            for await exists in membershipUpdates() {
                if Task.isCancelled { return }
                project = exists ? try? await assignedProject() : nil
            }
        }
    }

    private func membershipUpdates() -> AsyncStream<Bool> {
        let link = Firestore.firestore().collection("projectMemberships").document(application.id)
        return AsyncStream { continuation in
            let listener = link.addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                if error != nil {
                    continuation.finish()
                } else if let snapshot, !snapshot.metadata.isFromCache {
                    continuation.yield(snapshot.exists)
                }
            }
            continuation.onTermination = { _ in listener.remove() }
        }
    }

    private func assignedProject() async throws -> Project? {
        let db = Firestore.firestore()
        let link = try await db.collection("projectMemberships").document(application.id).getDocument(source: .server)
        guard link.exists else { return nil }
        let membership = try link.data(as: ProjectMembership.self)
        guard membership.applicationID == application.id, membership.studentID == application.studentID else { return nil }
        let assigned = try await db.collection("projects").document(membership.projectID)
            .getDocument(source: .server).data(as: Project.self)
        guard assigned.id == membership.projectID, assigned.opportunityID == application.opportunityID,
              assigned.studentIDs.contains(application.studentID), assigned.status == .active else { return nil }
        return assigned
    }
}
