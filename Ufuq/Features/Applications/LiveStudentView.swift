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

    init(store: LiveApplications, explore: Bool) {
        _store = State(initialValue: store)
        self.explore = explore
    }

    var body: some View {
        Group {
            if explore {
                exploreList
            } else {
                MyApplicationsView(store: store)
            }
        }
        .task { await store.load() }
    }

    private var exploreList: some View {
        List {
            if store.busy && store.opportunities.isEmpty { UfuqPageLoadingView("Loading opportunities…") }
            if let error = store.error {
                Section {
                    Label("Unable to Load Opportunities", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).foregroundStyle(UfuqTheme.secondaryText)
                    Button("Retry") { Task { await store.load() } }
                }
            } else {
                let now = Date()
                let published = store.opportunities.filter { $0.isOpenForApplications(at: now) }
                if !store.busy && published.isEmpty {
                    ContentUnavailableView("No Opportunities Yet", systemImage: "safari",
                        description: Text("Published opportunities will appear here."))
                }
                ForEach(published) { opportunity in
                    NavigationLink {
                        LiveApplicationForm(store: store, opportunity: opportunity)
                    } label: {
                        OpportunityRow(opportunity: opportunity)
                    }.listRowBackground(Color.clear.ufuqGlass(radius: UfuqTheme.controlRadius))
                }
            }
        }
        .navigationTitle("Explore")
        .scrollContentBackground(.hidden).background { WorkspaceBackground() }
        .refreshable { await store.load() }
    }
}

struct LiveApplicationForm: View {
    @Bindable var store: LiveApplications
    let opportunity: Opportunity
    @State private var original: Application?
    @State private var motivation = ""
    @State private var experience = ""
    // Reconfirm eligibility when reviewing; this UI checkbox never grants backend permissions.
    @State private var eligibilityConfirmed = false
    @State private var reviewing = false
    @State private var saving = false
    @State private var submitting = false
    @State private var sharingConsent = false
    @State private var submissionSucceeded = false
    @Environment(\.showSuccess) private var showSuccess
    @Environment(\.showApplicationSubmitted) private var showApplicationSubmitted
    @State private var message: String?
    @State private var initialized = false
    @State private var showingCVPicker = false
    @State private var processingCV = false
    @State private var cvError: String?
    @State private var cvPreview: CVPreviewSource?

    private var cvFileName: String? {
        return store.profile?.cv?.fileName
    }
    private var wordCount: Int { motivation.split(whereSeparator: { $0.isWhitespace }).count }
    private var validationMessage: String? {
        if store.pendingCV != nil { return "Save your CV before continuing." }
        if store.profile == nil { return "Complete your student profile before applying." }
        return ApplicationSubmissionValidation.message(
            motivation: motivation, experience: experience, consent: !reviewing || sharingConsent,
            eligibility: eligibilityConfirmed, hasCV: cvFileName != nil,
            status: opportunity.status, deadline: opportunity.applicationDeadline)
    }

    var body: some View {
        Group {
            if let application = original, application.status != .draft {
                ApplicationStatusView(store: store, applicationID: application.id)
            } else if let reason = store.placementRestriction {
                WorkspacePage(title: "Apply") {
                    Label(reason, systemImage: "info.circle")
                }
            } else {
                editor
            }
        }
        // The prototype presents Apply as a focused flow; the four role tabs remain on its parent screens.
        .toolbar(.hidden, for: .tabBar)
        .scrollDismissesKeyboard(.interactively)
        .disabled(saving || processingCV || submitting)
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
        .safeAreaInset(edge: .bottom) {
            if submissionSucceeded {
                NavigationLink("View applications") { MyApplicationsView(store: store) }
                    .buttonStyle(DirectoryGlassButtonStyle())
                    .padding(.horizontal, UfuqTheme.spacing)
            }
        }
        .alert("Application", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) { }
        } message: { Text(message ?? "") }
    }

    @FocusState private var focusedApplicationField: String?
    @State private var motivationTouched = false

    private var editor: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    opportunitySummary.id("application-top")
                    VStack(alignment: .leading, spacing: 22) {
                        formHeading("Your profile & CV", tint: UfuqTheme.action)
                        applicantSummary
                    }
                    if reviewing {
                        VStack(alignment: .leading, spacing: 22) {
                            formHeading("Your application", tint: UfuqTheme.action)
                            reviewDetails
                        }
                        Toggle("I agree to share this application, my profile and selected CV with \(opportunity.organizationName).",
                               isOn: $sharingConsent)
                            .font(.subheadline).tint(UfuqTheme.action)
                    } else {
                        VStack(alignment: .leading, spacing: 22) {
                            formHeading("Application statement", tint: UfuqTheme.action)
                            motivationField
                            experienceField
                        }
                        VStack(alignment: .leading, spacing: 22) {
                            formHeading("Eligibility", tint: UfuqTheme.action)
                            eligibilityConfirmation
                        }
                    }
                    if let validationMessage {
                        Label(validationMessage, systemImage: "info.circle")
                            .font(.subheadline)
                            .foregroundStyle(UfuqTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(UfuqTheme.spacing)
                .padding(.bottom, 24)
                .frame(maxWidth: 650, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background { WorkspaceBackground() }
            .foregroundStyle(UfuqTheme.ink)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(reviewing ? "Review application" : "Apply")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Group {
                    if let field = focusedApplicationField {
                        HStack {
                            if field == "motivation" {
                                Button("Next") { focusedApplicationField = "experience" }
                            }
                            Spacer()
                            Button("Done") { focusedApplicationField = nil }
                        }
                        .frame(minHeight: 44)
                    } else {
                        actions
                    }
                }
                    .padding(.horizontal, UfuqTheme.spacing)
                    .padding(.vertical, UfuqTheme.contentSpacing)
                    .background(UfuqTheme.background)
                    .overlay(alignment: .top) { Divider() }
            }
            .onChange(of: reviewing) { _, _ in
                sharingConsent = false
                scroll.scrollTo("application-top", anchor: .top)
            }
            .onChange(of: focusedApplicationField) { old, field in
                if old == "motivation" { motivationTouched = true }
                guard let field else { return }
                withAnimation { scroll.scrollTo(field, anchor: .center) }
            }
            .onChange(of: experience) { _, _ in
                guard focusedApplicationField == "experience" else { return }
                scroll.scrollTo("experience", anchor: .bottom)
            }
        }
    }

    private func formHeading(_ title: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4, height: 26)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 8)
    }

    private var opportunitySummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(opportunity.title).font(.title2.bold())
            Text("\(opportunity.arrangement.rawValue.capitalized) · \(opportunity.location)")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            if let deadline = opportunity.applicationDeadline {
                Label("Apply by \(deadline.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
            HStack(spacing: 4) {
                Capsule().fill(UfuqTheme.action).frame(height: 4)
                Capsule().fill(reviewing ? UfuqTheme.action : UfuqTheme.border).frame(height: 4)
            }
            .accessibilityHidden(true)
            Text(reviewing ? "Step 2 of 2 · Review & submit" : "Step 1 of 2 · Application details")
                .font(.subheadline.weight(.medium)).foregroundStyle(UfuqTheme.action)
        }
    }

    private var applicantSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let profile = store.profile {
                Text("\(store.account.displayName) · \(profile.programme)").font(.subheadline)
                if let name = cvFileName {
                    CVAttachmentRow(fileName: name) {
                        if let cv = store.profile?.cv {
                            cvPreview = CVPreviewSource(document: cv)
                        }
                    }
                } else {
                    Label("Upload your CV to continue",
                          systemImage: "doc.text")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
                if !reviewing {
                    Button {
                        showingCVPicker = true
                    } label: {
                        Label(processingCV ? "Uploading CV…" : (cvFileName == nil ? "Upload CV" : "Replace CV"),
                              systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .ufuqGlass(radius: UfuqTheme.controlRadius, interactive: true)
                    }
                    .buttonStyle(.plain)
                    Text("PDF · Up to 10 MiB · Updates your profile CV")
                        .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    if let cvError {
                        Label(cvError, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                        if let pending = store.pendingCV {
                            Text("Pending upload · \(pending.fileName)")
                                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                            Button("Retry saving CV") {
                                Task { await retryCVSave() }
                            }.frame(minHeight: 44)
                        }
                    }
                }
            } else {
                Text(store.account.displayName).font(.subheadline)
                Text("Complete your student profile before applying.")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
        }
    }

    private var motivationField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Why are you interested?").font(.subheadline.weight(.semibold))
            applicationField("Tell the opportunity team why you would like to apply",
                             text: $motivation, focus: "motivation")
                .accessibilityLabel("Motivation, required, maximum 250 words")
            Text("\(wordCount) / 250 words").font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(wordCount > 250 ? UfuqTheme.destructive : .secondary)
            if wordCount > 250 {
                Text("Shorten your statement to 250 words to continue.")
                    .font(.caption).foregroundStyle(UfuqTheme.destructive)
            }
            if motivationTouched && wordCount == 0 {
                Text("Required: tell the opportunity team why you are interested.")
                    .font(.caption).foregroundStyle(UfuqTheme.destructive)
            }
        }
    }

    private var experienceField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Relevant experience (optional)").font(.subheadline.weight(.semibold))
            applicationField("Describe relevant projects or skills", text: $experience, focus: "experience")
                .accessibilityLabel("Relevant experience, optional")
        }
    }

    private func applicationField(_ prompt: String, text: Binding<String>, focus: String) -> some View {
        TextField(prompt, text: text, axis: .vertical)
            .font(.body).lineLimit(3...8)
            .focused($focusedApplicationField, equals: focus)
            .id(focus)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
            .ufuqGlass(radius: 12)
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(focusedApplicationField == focus ? UfuqTheme.action : UfuqTheme.border,
                                  lineWidth: focusedApplicationField == focus ? 2 : 1)
                    .allowsHitTesting(false)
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
                    Text("I can commit to the placement dates.").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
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
        VStack(alignment: .leading, spacing: 12) {
            Text("Motivation").font(.headline)
            Text(motivation)
            if !experience.isEmpty {
                Text("Relevant Experience").font(.headline)
                Text(experience)
            }
            Label("Eligibility confirmed", systemImage: "checkmark.circle")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private var actions: some View {
        VStack(spacing: UfuqTheme.contentSpacing) {
            if reviewing {
                Button(submitting ? "Submitting…" : "Submit application") {
                    focusedApplicationField = nil
                    submitApplication()
                }
                    .buttonStyle(WorkspaceActionStyle(primary: true))
                    .disabled(validationMessage != nil)
                Button(saving ? "Saving…" : "Save draft") {
                    focusedApplicationField = nil
                    saveDraft()
                }
                    .buttonStyle(WorkspaceActionStyle())
                Button("Edit application") { reviewing = false }
                    .buttonStyle(WorkspaceActionStyle())
            } else {
                Button("Review application") {
                    focusedApplicationField = nil
                    reviewing = true
                }
                    .buttonStyle(WorkspaceActionStyle(primary: true)).disabled(validationMessage != nil)
                Button(saving ? "Saving…" : "Save draft") {
                    focusedApplicationField = nil
                    saveDraft()
                }
                    .buttonStyle(WorkspaceActionStyle())
            }
        }
    }

    private func selectCV(at url: URL) async {
        guard !processingCV else { return }
        processingCV = true
        cvError = nil
        defer { processingCV = false }
        do {
            let file = try await CVFile.read(at: url)
            try await store.uploadCV(file)
        } catch {
            cvError = error.localizedDescription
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

    private func submitApplication() {
        guard !saving, !submitting, !processingCV else { return }
        submitting = true
        Task {
            defer { submitting = false }
            do {
                original = try await store.submit(opportunity: opportunity, original: original,
                    motivation: motivation, experience: experience,
                    eligibility: eligibilityConfirmed, consent: sharingConsent)
                submissionSucceeded = true
                showApplicationSubmitted()
            } catch {
                submissionSucceeded = false
                message = error.localizedDescription
            }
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
                showSuccess("Draft saved in My applications")
            } catch { message = error.localizedDescription }
        }
    }
}
