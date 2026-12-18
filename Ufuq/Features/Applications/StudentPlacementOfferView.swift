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

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack(alignment: .top, spacing: UfuqTheme.compactSpacing) {
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    if let title = store.opportunities.first(where: { $0.id == application.opportunityID })?.title {
                        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    }
                    Text(application.status.applicationTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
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
            PlacementOfferTermsView(offer: offer)
            if application.status == .offered {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    if context.date < offer.responseDeadline {
                        Button(responding == .accepted ? "Accepting…" : "Accept offer") { pending = .accepted }
                            .buttonStyle(WorkspaceActionStyle(primary: true))
                            .disabled(responding != nil)
                        Button(responding == .declined ? "Declining…" : "Decline offer", role: .destructive) {
                            pending = .declined
                        }
                        .buttonStyle(UfuqDestructiveButtonStyle())
                        .disabled(responding != nil)
                    } else {
                        Text("Response deadline passed").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } else if application.status == .accepted {
                AcceptedOfferWorkspace(application: application)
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

private struct AcceptedOfferWorkspace: View {
    let application: Application
    @State private var project: Project?
    var body: some View {
        Group {
            if let project {
                NavigationLink {
                    ProjectWorkspaceView(project: project)
                } label: {
                    Label("Open onboarding", systemImage: "arrow.right")
                }
                .buttonStyle(WorkspaceActionStyle(primary: true))
            }
        }
        .task(id: application.id) { project = try? await assignedProject() }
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
