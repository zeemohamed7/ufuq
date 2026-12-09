import FirebaseFirestore
import SwiftUI
import UfuqModels

/// Publishers receive only submitted snapshots for opportunities they own.
struct PublisherApplicationsView: View {
    let account: UserAccount
    @State private var applications: [Application] = []
    @State private var listings: [Opportunity] = []
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var cvPreview: CVPreviewSource?

    var body: some View {
        WorkspacePage(title: "Applicants") {
            if loading { ProgressView("Loading applications…") }
            if let errorMessage {
                Text(errorMessage).font(.subheadline).foregroundStyle(.secondary)
                Button("Retry") { Task { await load() } }
            } else if !loading && applications.isEmpty {
                ContentUnavailableView("No applications yet", systemImage: "doc.text",
                    description: Text("Submitted applications for your opportunities will appear here."))
            }
            ForEach(applications) { application in
                UfuqCard {
                    Text(listings.first(where: { $0.id == application.opportunityID })?.title ?? "Opportunity")
                        .font(.headline)
                    Text(application.status.applicationTitle).font(.caption.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                    if let snapshot = application.snapshot {
                        Text(snapshot.displayName).font(.headline)
                        Text(snapshot.programme).font(.subheadline).foregroundStyle(.secondary)
                        if let cv = snapshot.cv {
                            Button { cvPreview = CVPreviewSource(document: cv) } label: {
                                Label("Preview CV", systemImage: "eye")
                            }.frame(minHeight: 44)
                        }
                    }
                    Text(application.motivation).font(.subheadline)
                    if !application.relevantExperience.isEmpty {
                        Text("Relevant experience").font(.subheadline.weight(.semibold))
                        Text(application.relevantExperience).font(.subheadline)
                    }
                    if let date = application.submittedAt {
                        Text("Submitted \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $cvPreview) { source in
            CVPreviewSheet(source: source, uid: account.id)
        }
    }

    @MainActor
    private func load() async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let db = Firestore.firestore()
            let documents = try await db.collection("opportunities")
                .whereField("publisherID", isEqualTo: account.id).getDocuments(source: .server)
            let owned = try documents.documents.map { document in
                let listing = try document.data(as: Opportunity.self)
                guard listing.id == document.documentID, listing.publisherID == account.id else {
                    throw NSError(domain: "Applications", code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "An opportunity has invalid ownership metadata."])
                }
                return listing
            }
            var received: [Application] = []
            for listing in owned {
                // Excluding drafts is essential: publishers cannot read private student drafts.
                let records = try await db.collection("applications")
                    .whereField("opportunityID", isEqualTo: listing.id)
                    .whereField("status", in: ["submitted", "reviewing", "offered", "accepted", "rejected", "declined", "withdrawn"])
                    .getDocuments(source: .server)
                for document in records.documents {
                    let application = try document.data(as: Application.self)
                    guard application.id == document.documentID,
                          application.opportunityID == listing.id, application.status != .draft else {
                        throw NSError(domain: "Applications", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "An application has invalid listing metadata."])
                    }
                    received.append(application)
                }
            }
            listings = owned
            applications = received.sorted { ($0.submittedAt ?? $0.createdAt) > ($1.submittedAt ?? $1.createdAt) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
