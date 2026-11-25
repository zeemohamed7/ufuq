import SwiftUI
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
        .navigationTitle(explore ? "Explore" : "Home")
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
    @State private var includeCV = false
    @State private var consent = false
    @State private var reviewing = false
    @State private var saving = false
    @State private var message: String?
    @State private var initialized = false

    private var editable: Bool { original == nil || original?.status == .draft }
    private var canSubmit: Bool {
        store.profile != nil && !motivation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (!opportunity.cvRequired || (includeCV && store.profile?.cv != nil)) &&
        opportunity.status == .published && (opportunity.applicationDeadline.map { $0 > Date() } ?? true)
    }

    var body: some View {
        Form {
            Section {
                Text(opportunity.title).font(.headline)
                Text(opportunity.organizationName)
                Text(opportunity.description)
                Text("Eligibility").font(.headline)
                Text(opportunity.eligibility)
                if let deadline = opportunity.applicationDeadline {
                    LabeledContent("Apply by", value: deadline.formatted(date: .abbreviated, time: .shortened))
                }
            }
            if editable {
                Section("Your profile") {
                    Text(store.account.displayName)
                    if let profile = store.profile {
                        Text(profile.programme)
                        if !profile.skills.isEmpty {
                            Text(profile.skills.map(\.applicationTitle).joined(separator: ", "))
                                .foregroundStyle(.secondary)
                        }
                        if let cv = profile.cv {
                            Toggle("Share \(cv.fileName)", isOn: $includeCV).disabled(reviewing)
                        } else {
                            Text(opportunity.cvRequired ? "A CV is required. Ask your profile administrator to add your CV before submitting." : "Your profile has no CV.")
                        }
                    } else {
                        Text("Ask your coordinator to provision your student profile before applying.")
                    }
                }
                Section("Application") {
                    if reviewing {
                        Text(motivation)
                        if !experience.isEmpty { Text(experience) }
                    } else {
                        Text("Motivation (required)").font(.headline)
                        TextField("Why are you interested?", text: $motivation, axis: .vertical)
                            .lineLimit(4...10).accessibilityLabel("Motivation, required")
                        Text("Relevant experience (optional)").font(.headline)
                        TextField("Describe relevant projects or skills", text: $experience, axis: .vertical)
                            .lineLimit(4...10).accessibilityLabel("Relevant experience, optional")
                    }
                }
                if reviewing {
                    Section {
                        Toggle("I consent to sharing the profile, selected CV and application shown above with this publisher.", isOn: $consent)
                        Button("Submit application") { persist(submit: true) }
                            .buttonStyle(UfuqPrimaryButtonStyle()).disabled(!consent || !canSubmit)
                        Button("Edit application") { reviewing = false; consent = false }.frame(minHeight: 44)
                    }
                } else {
                    Section {
                        Button("Review application") { reviewing = true; consent = false }
                            .buttonStyle(UfuqPrimaryButtonStyle()).disabled(!canSubmit)
                        Button("Save draft") { persist(submit: false) }
                            .frame(minHeight: 44).disabled(store.profile == nil)
                    }
                }
            } else if let application = original {
                Section("Application") {
                    Text(application.status.applicationTitle).font(.headline)
                    Text(application.motivation)
                    if !application.relevantExperience.isEmpty { Text(application.relevantExperience) }
                    if let snapshot = application.snapshot {
                        Text(snapshot.displayName)
                        Text(snapshot.programme)
                        Text(snapshot.cv?.fileName ?? "No CV shared")
                    }
                    if let date = application.submittedAt { Text("Submitted \(date.formatted())") }
                }
            }
            if saving { ProgressView("Saving…").accessibilityLabel("Saving application") }
        }
        .scrollContentBackground(.hidden).background(UfuqTheme.background)
        .foregroundStyle(UfuqTheme.ink)
        .disabled(saving)
        .navigationTitle(reviewing && editable ? "Review application" : "Application")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            original = store.application(for: opportunity.id)
            motivation = original?.motivation ?? ""
            experience = original?.relevantExperience ?? ""
            includeCV = original == nil ? store.profile?.cv != nil : original?.snapshot?.cv != nil
        }
        .alert("Application", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) { }
        } message: { Text(message ?? "") }
    }

    private func persist(submit: Bool) {
        guard !saving, !submit || (consent && canSubmit) else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                original = try await store.save(opportunity: opportunity, original: original,
                    motivation: motivation, experience: experience, includeCV: includeCV, submit: submit)
                message = submit ? "Application submitted." : "Draft saved. You can resume it from Home."
            } catch { message = error.localizedDescription }
        }
    }
}
