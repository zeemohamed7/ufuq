import SwiftUI
import UniformTypeIdentifiers
import UfuqModels

struct LiveStudentView: View {
    @State private var store: LiveApplications
    let explore: Bool

    init(account: UserAccount, explore: Bool) {
        _store = State(initialValue: LiveApplications(account: account))
        self.explore = explore
    }

    var body: some View {
        List {
            if store.busy { ProgressView("Loading…") }
            if let error = store.error {
                Section {
                    Label("Unable to load your workspace", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(error).foregroundStyle(.secondary)
                    Button("Retry") { Task { await store.load() } }
                }
            } else if explore {
                let published = store.opportunities.filter { $0.status == .published }
                if !store.busy && published.isEmpty {
                    ContentUnavailableView("No opportunities yet", systemImage: "safari",
                        description: Text("Published opportunities will appear here."))
                }
                ForEach(published) { opportunity in
                    NavigationLink {
                        LiveApplicationForm(store: store, opportunity: opportunity)
                    } label: {
                        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                            Text(opportunity.title).font(.headline)
                            Text(opportunity.organizationName).foregroundStyle(.secondary)
                            Label(opportunity.location, systemImage: "mappin.and.ellipse")
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, UfuqTheme.compactSpacing)
                    }.buttonStyle(.plain).listRowBackground(UfuqTheme.surface)
                }
            } else {
                Section("My applications") {
                    if !store.busy && store.applications.isEmpty {
                        Text("Your saved drafts and applications will appear here.").foregroundStyle(.secondary)
                    }
                    ForEach(store.applications) { application in
                        if let opportunity = store.opportunities.first(where: { $0.id == application.opportunityID }) {
                            NavigationLink {
                                LiveApplicationForm(store: store, opportunity: opportunity)
                            } label: {
                                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                                    Text(opportunity.title).font(.headline)
                                    Text(application.status.applicationTitle).foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            VStack(alignment: .leading) {
                                Text("Opportunity unavailable")
                                Text(application.status.applicationTitle).foregroundStyle(.secondary)
                            }
                        }
                    }
                }.listRowBackground(UfuqTheme.surface)
                Section {
                    NavigationLink {
                        LiveStudentView(account: store.account, explore: true)
                    } label: {
                        Label("Explore opportunities", systemImage: "safari")
                    }.buttonStyle(UfuqPrimaryButtonStyle())
                }.listRowBackground(Color.clear)
            }
        }
        .navigationTitle(explore ? "Explore" : "My applications")
        .scrollContentBackground(.hidden).background(UfuqTheme.background)
        .task { await store.load() }
        .refreshable { await store.load() }
    }
}

private struct LiveApplicationForm: View {
    @Bindable var store: LiveApplications
    let opportunity: Opportunity
    @State private var original: Application?
    @State private var motivation = ""
    @State private var experience = ""
    // Reconfirm eligibility when reviewing; this UI checkbox never grants backend permissions.
    @State private var eligibilityConfirmed = false
    @State private var reviewing = false
    @State private var saving = false
    @State private var message: String?
    @State private var initialized = false
    @State private var showingCVPicker = false
    @State private var processingCV = false
    @State private var cvError: String?
    @State private var cvPreview: CVPreviewSource?

    private var cvFileName: String? { store.profile?.cv?.fileName }
    private var editable: Bool { original == nil || original?.status == .draft }
    private var wordCount: Int { motivation.split(whereSeparator: { $0.isWhitespace }).count }
    private var canReview: Bool {
        store.profile != nil && wordCount > 0 && wordCount <= 250 && eligibilityConfirmed &&
        cvFileName != nil &&
        opportunity.status == .published && (opportunity.applicationDeadline.map { $0 > Date() } ?? true)
    }

    var body: some View {
        ScrollViewReader { scroll in
            // WorkspacePage supplies the prototype background, content inset and readable width.
            // Explicit groups avoid Form's automatic row separators and vertical padding.
            WorkspacePage(title: reviewing && editable ? "Review application" : "Apply") {
                opportunitySummary.id("application-top")
                if editable {
                    applicantSummary
                    if reviewing {
                        reviewDetails
                    } else {
                        motivationField
                        DisclosureGroup("Relevant experience (optional)") {
                            TextField("Describe relevant projects or skills", text: $experience, axis: .vertical)
                                .lineLimit(3...6)
                                .padding(UfuqTheme.contentSpacing)
                                .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                                .accessibilityLabel("Relevant experience, optional")
                        }.font(.subheadline)
                        eligibilityConfirmation
                    }
                    actions
                } else if let application = original {
                    UfuqCard {
                        Text(application.status.applicationTitle).font(.headline)
                        Text(application.motivation)
                        if !application.relevantExperience.isEmpty { Text(application.relevantExperience) }
                        if let snapshot = application.snapshot {
                            Text(snapshot.displayName)
                            Text(snapshot.programme)
                            Text(snapshot.cv?.fileName ?? "No CV shared")
                            if let cv = snapshot.cv {
                                // Submitted applications retain the exact CV version shared at submission.
                                Button("Preview CV") { cvPreview = CVPreviewSource(document: cv) }.frame(minHeight: 44)
                            }
                        }
                        if let date = application.submittedAt { Text("Submitted \(date.formatted())") }
                    }
                }
                if saving { ProgressView("Saving draft…").accessibilityLabel("Saving application draft") }
            }
            .onChange(of: reviewing) { _, _ in
                scroll.scrollTo("application-top", anchor: .top)
            }
        }
        // The prototype presents Apply as a focused flow; the four role tabs remain on its parent screens.
        .toolbar(.hidden, for: .tabBar)
        .scrollDismissesKeyboard(.interactively)
        .disabled(saving || processingCV)
        .sheet(item: $cvPreview) { source in
            CVPreviewSheet(source: source, uid: store.account.id)
        }
        .fileImporter(isPresented: $showingCVPicker, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url):
                Task { await selectCV(at: url) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    cvError = error.localizedDescription
                }
            }
        }
        .onAppear {
            // Seed the editor once so view updates cannot overwrite in-progress typing.
            guard !initialized else { return }
            initialized = true
            original = store.application(for: opportunity.id)
            motivation = original?.motivation ?? ""
            experience = original?.relevantExperience ?? ""
        }
        .alert("Application", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) { }
        } message: { Text(message ?? "") }
    }

    private var opportunitySummary: some View {
        UfuqCard {
            if editable {
                Text(reviewing ? "STEP 2 OF 2" : "STEP 1 OF 2")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(opportunity.title).font(.headline)
            Text("\(opportunity.arrangement.rawValue.capitalized) · \(opportunity.location)")
                .font(.subheadline).foregroundStyle(.secondary)
            if let deadline = opportunity.applicationDeadline {
                Text("Apply by \(deadline.formatted(date: .abbreviated, time: .omitted))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var applicantSummary: some View {
        UfuqCard {
            if let profile = store.profile {
                Text("\(store.account.displayName) · \(profile.programme)").font(.subheadline)
                if let name = cvFileName {
                    HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                        Label("\(name) · Attached", systemImage: "doc.text")
                            .font(.subheadline)
                        Spacer(minLength: 0)
                        Button {
                            if let cv = store.profile?.cv {
                                cvPreview = CVPreviewSource(document: cv)
                            }
                        } label: {
                            Image(systemName: "eye")
                                .font(.body.weight(.medium))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityLabel("Preview CV, \(name)")
                    }
                } else {
                    Label("Upload your CV to continue",
                          systemImage: "doc.text")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if !reviewing {
                    if processingCV {
                        ProgressView("Uploading CV…")
                    } else {
                        Button {
                            showingCVPicker = true
                        } label: {
                            Label(cvFileName == nil ? "Upload CV" : "Replace CV",
                                  systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(WorkspaceActionStyle())
                    }
                    Text("PDF · Up to 10 MiB · Updates your profile CV")
                        .font(.caption).foregroundStyle(.secondary)
                    if let cvError {
                        Label(cvError, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                        if let pending = store.pendingCV {
                            Text("Pending upload · \(pending.fileName)")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Retry saving CV") {
                                Task { await retryCVSave() }
                            }.frame(minHeight: 44)
                        }
                    }
                }
            } else {
                Text(store.account.displayName).font(.subheadline)
                Text("Complete your student profile before applying.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var motivationField: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Text("Why are you interested? *").font(.subheadline).foregroundStyle(.secondary)
            TextField("Tell the opportunity team why you would like to apply", text: $motivation, axis: .vertical)
                .font(.body).lineLimit(5...8)
                .padding(UfuqTheme.contentSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(UfuqTheme.background, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: UfuqTheme.controlRadius)
                        .strokeBorder(UfuqTheme.ink.opacity(0.3))
                        .allowsHitTesting(false)
                }
                .accessibilityLabel("Motivation, required, maximum 250 words")
            Text("\(wordCount) / 250 words").font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(wordCount > 250 ? UfuqTheme.ink : UfuqTheme.ink.opacity(0.7))
            if wordCount > 250 {
                Text("Shorten your statement to 250 words to continue.").font(.caption)
            }
        }
    }

    private var eligibilityConfirmation: some View {
        Button {
            eligibilityConfirmed.toggle()
        } label: {
            HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
                Image(systemName: eligibilityConfirmed ? "checkmark.square" : "square")
                    .font(.body.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    Text("I meet the eligibility requirements").font(.subheadline.weight(.semibold))
                    Text("I can commit to the placement dates.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle("I meet the eligibility requirements and can commit to the placement dates",
                   isOn: $eligibilityConfirmed)
        }
    }

    private var reviewDetails: some View {
        UfuqCard {
            Text("Motivation").font(.headline)
            Text(motivation)
            if !experience.isEmpty {
                Text("Relevant experience").font(.headline)
                Text(experience)
            }
            Label("Eligibility confirmed", systemImage: "checkmark.circle")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        VStack(spacing: UfuqTheme.contentSpacing) {
            if reviewing {
                // Submission stays with the trusted backend. A review must never imply it was sent.
                Text("Submission is being connected. You can save your draft and return later.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Save draft") { saveDraft() }
                    .buttonStyle(WorkspaceActionStyle(primary: true))
                Button("Edit application") { reviewing = false }
                    .buttonStyle(WorkspaceActionStyle())
            } else {
                Button("Review application") { reviewing = true }
                    .buttonStyle(WorkspaceActionStyle(primary: true)).disabled(!canReview)
                Button("Save draft") { saveDraft() }
                    .buttonStyle(WorkspaceActionStyle())
                    .disabled(store.profile == nil)
            }
        }
    }

    private func selectCV(at url: URL) async {
        guard !processingCV else { return }
        processingCV = true
        cvError = nil
        let previousPendingID = store.pendingCV?.id
        defer { processingCV = false }
        do {
            let file = try await CVFile.read(at: url)
            try await store.uploadCV(file)
        } catch {
            cvError = store.pendingCV?.id != previousPendingID
                ? "Your PDF uploaded, but saving it to your profile failed. Retry saving the CV. \(error.localizedDescription)"
                : error.localizedDescription
        }
    }

    private func retryCVSave() async {
        guard !processingCV else { return }
        processingCV = true
        cvError = nil
        defer { processingCV = false }
        do {
            try await store.savePendingCV()
        } catch {
            cvError = "Your profile could not be updated. You can retry saving this CV. \(error.localizedDescription)"
        }
    }

    private func saveDraft() {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                original = try await store.saveDraft(opportunity: opportunity, original: original,
                    motivation: motivation, experience: experience)
                message = "Draft saved. You can resume it from My applications."
            } catch { message = error.localizedDescription }
        }
    }
}
