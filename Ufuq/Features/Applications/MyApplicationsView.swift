import SwiftUI
import UfuqModels

struct MyApplicationsView: View {
    @Bindable var store: LiveApplications
    @State private var selectedApplicationID: String?
    @State private var section: ApplicationSection = .active
    @State private var showingWithdrawalSuccess = false

    private var records: [Application] {
        store.applications.filter { $0.status.section == section }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        WorkspacePage(title: "My Applications") {
            Picker("Application section", selection: $section) {
                ForEach(ApplicationSection.allCases, id: \.self) { section in
                    Text("\(section.title) \(store.applications.filter { $0.status.section == section }.count)")
                        .tag(section)
                }
            }.pickerStyle(.segmented)

            if store.busy { ProgressView("Loading applications…") }
            if let error = store.error {
                UfuqCard {
                    Label("Unable to Load Applications", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).font(.subheadline)
                    Button("Retry") { Task { await store.load() } }
                }
            } else if !store.busy && records.isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: section == .drafts ? "square.and.pencil" : "doc.text")
                } description: {
                    Text(emptyMessage)
                }
            }
            ForEach(records) { application in
                let opportunity = store.opportunities.first { $0.id == application.opportunityID }
                UfuqCard {
                    Text(application.status.applicationTitle).font(.caption.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                    Text(opportunity?.title ?? "Opportunity unavailable").font(.headline)
                    if let opportunity {
                        Text(opportunity.organizationName).font(.subheadline).foregroundStyle(.secondary)
                    }
                    ApplicationDates(application: application, compact: true)
                    if application.status == .draft, let reason = store.placementRestriction {
                        Label(reason, systemImage: "info.circle").font(.subheadline)
                    } else if application.status == .draft, let opportunity {
                        NavigationLink {
                            LiveApplicationForm(store: store, opportunity: opportunity)
                        } label: {
                            Text(application.status.nextActionTitle)
                        }.buttonStyle(WorkspaceActionStyle(primary: true))
                    } else {
                        Button(application.status.nextActionTitle) {
                            selectedApplicationID = application.id
                        }.buttonStyle(WorkspaceActionStyle())
                    }
                    if application.status.canWithdraw {
                        WithdrawApplicationButton(store: store, application: application) {
                            showingWithdrawalSuccess = true
                        }
                    }
                }
            }
            NavigationLink {
                LiveStudentView(store: store, explore: true)
            } label: {
                Label("Explore opportunities", systemImage: "safari")
            }.buttonStyle(WorkspaceActionStyle())
        }
        // Keep the destination alive when acceptance moves the row to History.
        .navigationDestination(item: $selectedApplicationID) { id in
            ApplicationStatusView(store: store, applicationID: id)
        }
        .refreshable { await store.load() }
        .alert("Application withdrawn", isPresented: $showingWithdrawalSuccess) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("You can find this application in History.")
        }
    }

    private var emptyTitle: String {
        switch section {
        case .active: "No Active Applications"
        case .drafts: "No Saved Drafts"
        case .history: "No Application History"
        }
    }

    private var emptyMessage: String {
        switch section {
        case .active: "Submitted applications and offers will appear here."
        case .drafts: "Start an application from Explore and save it to continue later."
        case .history: "Accepted, declined, unsuccessful and withdrawn applications will appear here."
        }
    }
}

struct ApplicationStatusView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Bindable var store: LiveApplications
    let applicationID: String
    var showsOffer = true
    @State private var cvPreview: CVPreviewSource?
    @State private var showingWithdrawalSuccess = false

    private var application: Application? { store.applications.first { $0.id == applicationID } }
    private var presentedOffer: PlacementOffer? { showsOffer ? application?.offer : nil }

    var body: some View {
        WorkspacePage(title: presentedOffer == nil ? "Application Status" : "Placement Offer") {
            if let application, let offer = presentedOffer {
                StudentPlacementOfferView(store: store, application: application, offer: offer)
            } else if let application {
                let opportunity = store.opportunities.first { $0.id == application.opportunityID }
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("Your Application").font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(opportunity?.title ?? "Opportunity unavailable")
                        .font(.headline)
                    Label(application.status.applicationTitle,
                          systemImage: application.status == .accepted ? "checkmark.circle.fill" : "circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(application.status.indicatorColor)
                    if application.status != .accepted {
                        Text(application.status.studentGuidance)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let cv = application.snapshot?.cv {
                    cvAttachment(cv)
                }
                Divider()
                applicationAnswer("Motivation", text: application.motivation.isEmpty
                                  ? "No motivation saved." : application.motivation)
                if !application.relevantExperience.isEmpty {
                    Divider()
                    applicationAnswer("Relevant Experience", text: application.relevantExperience)
                }
                if let snapshot = application.snapshot {
                    Text(snapshot.programme).font(.subheadline).foregroundStyle(.secondary)
                }
                if application.status.canWithdraw {
                    WithdrawApplicationButton(store: store, application: application) {
                        showingWithdrawalSuccess = true
                    }
                }
            } else {
                ContentUnavailableView("Application Unavailable", systemImage: "doc.text",
                    description: Text("Return to My applications and refresh your records."))
            }
        }
        .sheet(item: $cvPreview) { source in
            CVPreviewSheet(source: source, uid: store.account.id)
        }
        .alert("Application withdrawn", isPresented: $showingWithdrawalSuccess) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("You can find this application in History.")
        }
    }

    private func applicationAnswer(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).lineSpacing(3)
        }
    }

    private func cvAttachment(_ cv: UfuqModels.DocumentReference) -> some View {
        Button { cvPreview = CVPreviewSource(document: cv) } label: {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Label(cv.fileName, systemImage: "doc.text")
                    .multilineTextAlignment(.leading)
                Spacer(minLength: UfuqTheme.compactSpacing)
                Image(systemName: "eye").accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(UfuqTheme.ink)
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .frame(minHeight: 52)
            .background(reduceTransparency ? UfuqTheme.surface : Color.clear,
                        in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
            .glassEffect(
                reduceTransparency ? .identity : .regular.interactive(),
                in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
            )
            .contentShape(RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Preview \(cv.fileName)")
    }
}

private struct ApplicationDates: View {
    let application: Application
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            if application.status == .draft {
                Text("Saved \(application.updatedAt.formatted(date: .abbreviated, time: .omitted))")
            } else {
                if let submitted = application.submittedAt {
                    Text("Submitted \(submitted.formatted(date: .abbreviated, time: .omitted))")
                } else {
                    Text("Created \(application.createdAt.formatted(date: .abbreviated, time: .omitted))")
                }
                if !compact || application.status == .reviewing || application.status == .shortlisted || application.status.section == .history {
                    Text("Updated \(application.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                }
            }
        }.font(.caption).foregroundStyle(.secondary)
    }
}

private struct WithdrawApplicationButton: View {
    @Bindable var store: LiveApplications
    let application: Application
    let onSuccess: () -> Void
    @State private var confirming = false
    @State private var errorMessage: String?

    var body: some View {
        Button(role: .destructive) { confirming = true } label: {
            if store.withdrawingIDs.contains(application.id) {
                ProgressView("Withdrawing…").tint(UfuqTheme.destructive)
            } else {
                Text("Withdraw application")
            }
        }
        .buttonStyle(UfuqDestructiveButtonStyle())
        .disabled(store.busy || store.withdrawingIDs.contains(application.id))
        .alert("Withdraw this application?", isPresented: $confirming) {
            Button("Withdraw application", role: .destructive) {
                Task {
                    guard !store.withdrawingIDs.contains(application.id) else { return }
                    do {
                        try await store.withdraw(applicationID: application.id)
                        // The parent owns success presentation because this button disappears after withdrawal.
                        onSuccess()
                    } catch { errorMessage = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("You will no longer be considered for this opportunity.")
        }
        .alert("Unable to withdraw", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }
}


/// Notification links resolve the current owner's application from Firestore.
struct StudentApplicationStatusDestination: View {
    @State private var store: LiveApplications
    @State private var loaded = false
    let applicationID: String

    init(account: UserAccount, applicationID: String) {
        _store = State(initialValue: LiveApplications(account: account))
        self.applicationID = applicationID
    }

    var body: some View {
        Group {
            if loaded {
                ApplicationStatusView(store: store, applicationID: applicationID)
            } else if let error = store.error {
                ContentUnavailableView {
                    Label("Unable to Load Application", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { Task { await load() } }
                }
            } else {
                ProgressView("Loading application…")
            }
        }
        .task { await load() }
    }

    private func load() async {
        await store.load()
        loaded = store.error == nil
    }
}
