import SwiftUI
import PhotosUI
import UfuqModels

struct OpportunityEditorView: View {
    let readOnly: Bool
    @Environment(\.showSuccess) private var showSuccess
    let onSaved: () -> Void
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(OpportunityExitGuard.self) private var exitGuard
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editor: OpportunityEditorState
    @State private var showSkills = false
    @State private var preview = false
    @State private var publishing = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var uploadingImage = false
    @State private var imageError: String?
    @State private var organizationEdited = false
    @State private var organizationLoadFailed = false
    @FocusState private var focused: String?

    init(original: Opportunity?, readOnly: Bool = false, onSaved: @escaping () -> Void) {
        self.readOnly = readOnly
        self.onSaved = onSaved
        _editor = State(initialValue: OpportunityEditorState(original: original))
    }
    private var editable: Bool { editor.editable && !readOnly }
    private var authorized: Bool {
        authentication.role == .industryPartner &&
        (editor.record == nil || editor.record?.canManagePosting(authentication.account?.id) == true)
    }
    private var muted: Color { scheme == .dark ? Color(red: 0.72, green: 0.74, blue: 0.83) : Color(red: 0.30, green: 0.33, blue: 0.41) }
    private var completion: [Bool] { editor.draft.sectionCompletion() }
    private var publishIssue: String? {
        let draft = editor.draft
        if let message = draft.validationMessage { return message }
        let required = [("title", draft.title), ("organization name", draft.organizationName),
                        ("summary", draft.description), ("location", draft.location),
                        ("eligibility requirements", draft.eligibility)]
        if let missing = required.first(where: { $0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return "Add the \(missing.0) before publishing."
        }
        if draft.startDate == nil { return "Choose a start date." }
        if draft.endDate == nil { return "Choose an end date." }
        if let issue = draft.endDateError ?? draft.deadlineError { return issue }
        guard let deadline = draft.applicationDeadline, deadline > .now else {
            return "Choose a future application deadline."
        }
        return completion.allSatisfy { $0 } ? nil : "Set at least one available place."
    }

    private var places: Binding<Int> {
        Binding(get: { max(1, Int(editor.draft.capacityText) ?? 1) }, set: { editor.draft.capacityText = String(max(1, $0)) })
    }

    var body: some View {
        @Bindable var editor = editor
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if dynamicTypeSize >= .xxLarge { editorTitle }
                VStack(alignment: .leading, spacing: 8) {
                    Text(editable ? "Draft · Not visible to students" : "\(editor.record?.status.rawValue.capitalized ?? "") · Read only").font(.headline)
                    Text(editable ? "Publish when you're ready to share this opportunity with students." : "Existing applications are kept.")
                        .foregroundStyle(muted)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .ufuqGlass(radius: 14)
                    .overlay { RoundedRectangle(cornerRadius: 14).stroke(UfuqTheme.action.opacity(0.4)) }
                progress
                coverImageSection
                VStack(alignment: .leading, spacing: 22) {
                    field("Title", text: $editor.draft.title, limit: 200)
                    field("Organization name", text: $editor.draft.organizationName, limit: 200)
                    if organizationLoadFailed {
                        Text("Couldn’t load your organization name. You can enter it above.")
                            .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    field("Summary", text: $editor.draft.description, multiline: true, limit: 20000)
                    field("Objectives (optional)", text: $editor.draft.objectives, multiline: true, limit: 5000)
                    field("Key deliverables (optional)", text: $editor.draft.deliverables, multiline: true, limit: 5000)
                    skills
                }
                .disabled(!editable || !authorized || publishing)
                VStack(alignment: .leading, spacing: 22) {
                    heading("Location & Commitment")
                    field("Location", text: $editor.draft.location, limit: 500)
                    workMode
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            dateField("Start date", value: $editor.draft.startDate)
                            dateField("End date", value: $editor.draft.endDate)
                        }
                        VStack(alignment: .leading, spacing: 16) {
                            dateField("Start date", value: $editor.draft.startDate)
                            dateField("End date", value: $editor.draft.endDate)
                        }
                    }
                    if let message = editor.draft.endDateError { validation(message) }
                    HStack(alignment: .firstTextBaseline, spacing: UfuqTheme.contentSpacing) {
                        Text("Duration").font(.subheadline.weight(.semibold))
                        Text(editor.draft.durationWeeks().map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) weeks" } ?? "—")
                            .font(.subheadline).foregroundStyle(muted)
                    }
                    .accessibilityElement(children: .combine)
                    dateField("Application deadline", value: $editor.draft.applicationDeadline)
                    if let message = editor.draft.deadlineError { validation(message) }
                    if let deadline = editor.draft.applicationDeadline, deadline <= Date() {
                        validation("Choose a future deadline before publishing.")
                    }
                    Stepper(value: places, in: 1...Int.max) {
                        Text("Available places: \(places.wrappedValue)").font(.subheadline.weight(.semibold))
                    }.frame(minHeight: 48)
                }.disabled(!editable || !authorized || publishing)
                VStack(alignment: .leading, spacing: 22) {
                    heading("Participation Requirements")
                    field("Eligibility / requirements", text: $editor.draft.eligibility, multiline: true, limit: 5000)
                    Toggle("CV required", isOn: $editor.draft.cvRequired).frame(minHeight: 44)
                }.disabled(!editable || !authorized || publishing)
                if let error = editor.error { validation(error) }
            }
            .padding(20).padding(.bottom, 24)
            .frame(maxWidth: 650).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
                .background(UfuqTheme.background)
                .overlay(alignment: .bottom) { Divider() }
        }
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink).tint(UfuqTheme.action)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if editable, focused == nil { footer }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if editable, focused != nil {
                    Spacer()
                    Button { focused = nil } label: {
                        Label("Hide keyboard", systemImage: "keyboard.chevron.compact.down")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.visible, for: .tabBar)
        .onAppear { updateExitGuard() }
        .task(id: authentication.account?.id) { await prefillOrganization() }
        .onChange(of: editor.draft.organizationName) { _, _ in organizationEdited = true }
        .onChange(of: editor.draft) { _, _ in
            updateExitGuard()
            if editable, authorized, let uid = authentication.account?.id { editor.schedule(uid: uid, onSaved: onSaved) }
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await uploadImage(item) }
        }
        .onChange(of: uploadingImage) { _, _ in updateExitGuard() }
        .onChange(of: editor.saving) { _, _ in updateExitGuard() }
        .onChange(of: editor.dirty) { _, _ in updateExitGuard() }
        .onDisappear { exitGuard.needsWarning = false; exitGuard.saving = false; exitGuard.discard = nil }
        .sheet(isPresented: $showSkills) { skillPicker }
        .sheet(isPresented: $preview) { previewSheet }
    }

    @MainActor private func prefillOrganization() async {
        guard editable, authorized, !organizationEdited,
              editor.draft.organizationName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let uid = authentication.account?.id else { return }
        do {
            let name = try await OpportunityPostingService().organizationName(uid: uid)
            guard !Task.isCancelled, authentication.account?.id == uid, editable, authorized,
                  !organizationEdited,
                  editor.draft.organizationName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            guard let name else { organizationLoadFailed = true; return }
            organizationLoadFailed = false
            editor.draft.organizationName = name
        } catch {
            if !Task.isCancelled, authentication.account?.id == uid { organizationLoadFailed = true }
        }
    }

    private var coverImageSection: some View {
        let hasCover = editor.draft.coverImage != nil
        return VStack(alignment: .leading, spacing: 12) {
            Label("Cover image (optional)", systemImage: "photo")
                .font(.headline).foregroundStyle(OpportunityPalette.cyan)
            if let image = editor.draft.coverImage {
                OpportunityCoverImage(image: image, height: 190)
            }
            if editable {
                Text("Choose a photo of the opportunity or workplace.")
                    .font(.subheadline).foregroundStyle(muted)
                PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                    Label(hasCover ? "Replace photo" : "Choose photo", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(OpportunityPalette.cyan.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }.disabled(uploadingImage || publishing || !authorized)
                if editor.draft.coverImage != nil {
                    Button("Remove image", role: .destructive) { editor.draft.coverImage = nil; imageError = nil }
                        .frame(minHeight: 44).disabled(uploadingImage || publishing || !authorized)
                }
                if uploadingImage { UfuqLoadingView("Uploading image…") }
                if let imageError { validation(imageError) }
            } else if editor.draft.coverImage == nil {
                Text("No image added").font(.subheadline).foregroundStyle(muted)
            }
        }
    }

    private func uploadImage(_ item: PhotosPickerItem) async {
        guard editable, authorized, !uploadingImage, let uid = authentication.account?.id else { return }
        uploadingImage = true; imageError = nil; updateExitGuard()
        defer { uploadingImage = false; selectedPhoto = nil; updateExitGuard() }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw NSError(domain: "OpportunityImage", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "The selected photo could not be loaded."])
            }
            let image = try await OpportunityImageUploader().upload(data, uid: uid)
            guard authentication.account?.id == uid, authorized, editable else { return }
            editor.draft.coverImage = image
            // The existing autosave observes this change; a successful upload alone
            // never claims that the Firestore draft was saved.
        } catch { imageError = error.localizedDescription }
    }

    private var editorTitle: some View {
        Text(editable ? "Edit Opportunity" : "Opportunity Listing")
            .font(.title3.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                focused = nil
                exitGuard.request { dismiss() }
            } label: {
                Image(systemName: "xmark").font(.title3).frame(width: 44, height: 44)
            }.accessibilityLabel("Close opportunity editor")
            VStack(alignment: .leading, spacing: 4) {
                if dynamicTypeSize < .xxLarge { editorTitle }
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(saveStatus(now: context.date)).font(.caption).foregroundStyle(muted)
                }
            }
            Spacer(minLength: 0)
            Button {
                focused = nil
                preview = true
            } label: {
                Group {
                    if dynamicTypeSize >= .xxLarge {
                        Image(systemName: "eye")
                    } else {
                        Text("Preview").fixedSize().padding(.horizontal, 12)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Capsule())
                .overlay { Capsule().stroke(UfuqTheme.border) }
            }
            .accessibilityLabel("Preview")
            .disabled(uploadingImage)
        }
    }
    private var progress: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(completion.filter { $0 }.count) of \(completion.count) sections complete").foregroundStyle(muted)
            HStack(spacing: 4) {
                ForEach(completion.indices, id: \.self) { index in
                    Capsule().fill(completion[index] ? sectionColor(index) : UfuqTheme.border).frame(height: 4)
                }
            }.accessibilityLabel("Form completion").accessibilityValue("\(completion.filter { $0 }.count) of \(completion.count) sections")
            Text("All fields are required to publish unless marked optional.").font(.subheadline).foregroundStyle(muted)
        }
    }
    private var footer: some View {
        VStack(spacing: 4) {
            Button("Preview & publish →") { focused = nil; preview = true }.buttonStyle(UfuqPrimaryButtonStyle()).disabled(uploadingImage)
            Button(editor.saving ? "Saving…" : "Save draft") { Task { await save() } }
                .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                .disabled(editor.saving || publishing || uploadingImage || !authorized)
        }.padding(.horizontal, 20).padding(.vertical, 12)
            .background(UfuqTheme.background)
            .overlay(alignment: .top) { Divider() }
    }
    private func sectionColor(_ index: Int) -> Color {
        switch index { case 1: OpportunityPalette.cyan; case 2: OpportunityPalette.gold; default: UfuqTheme.action }
    }
    private func heading(_ title: String) -> some View {
        let index = title == "Location & commitment" ? 1 : title == "Participation requirements" ? 2 : 0
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(sectionColor(index)).frame(width: 4, height: 26)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
        }.padding(.top, 8)
    }
    private func field(_ title: String, text: Binding<String>, multiline: Bool = false, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(title, text: text, prompt: Text(title).foregroundStyle(UfuqTheme.secondaryText), axis: multiline ? .vertical : .horizontal)
                .lineLimit(multiline ? 3...Int.max : 1...1)
                .focused($focused, equals: title)
                .padding(14).frame(minHeight: 48)
                .ufuqGlass(radius: 12)
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(focused == title ? UfuqTheme.action : UfuqTheme.border, lineWidth: focused == title ? 2 : 1) }
                .accessibilityLabel(title)
            if text.wrappedValue.unicodeScalars.count > limit { validation("Use at most \(limit) characters.") }
        }
    }
    private func dateField(_ title: String, value: Binding<Date?>) -> some View {
        OpportunityDateInput(title: title, value: value)
    }
    private var workMode: some View {
        HStack(spacing: 4) {
            mode("On-site", .onsite)
            mode("Hybrid", .hybrid)
            mode("Remote", .remote)
        }.padding(4).ufuqGlass(radius: 14)
            .accessibilityElement(children: .contain).accessibilityLabel("Work mode")
    }
    private func mode(_ title: String, _ value: WorkingArrangement) -> some View {
        let selected = editor.draft.arrangement == value
        return Button { editor.draft.arrangement = value } label: {
            Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? UfuqTheme.onAction : UfuqTheme.ink)
                .background(selected ? UfuqTheme.action : .clear, in: RoundedRectangle(cornerRadius: 10))
        }.accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(selected ? "Selected" : "Not selected")
    }
    private var skills: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Skill clusters (optional)").font(.subheadline.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], alignment: .leading, spacing: 8) {
                ForEach(editor.draft.skillClusters, id: \.self) { skill in
                    Button { editor.draft.skillClusters.removeAll { $0 == skill } } label: {
                        HStack { Text(skill.postingTitle); Image(systemName: "xmark") }
                            .font(.subheadline).padding(.horizontal, 12).frame(minHeight: 44)
                            .background(UfuqTheme.surface, in: Capsule())
                    }.accessibilityLabel("Remove \(skill.postingTitle)")
                }
                Button("+ Add skills") { showSkills = true }.frame(minHeight: 44)
            }
        }
    }
    private var skillPicker: some View {
        OpportunitySkillsSheet(selected: $editor.draft.skillClusters,
                               listingText: editor.draft.title + " " + editor.draft.description)
    }
    private var previewSheet: some View {
        NavigationStack {
            OpportunityDetailPage(title: "Preview", draft: editor.draft) {
                    if let error = editor.error { validation(error) }
                    if editable {
                        if let publishIssue { validation(publishIssue) }
                        Button(publishing ? "Publishing…" : "Publish opportunity") { Task { await publish() } }
                            .buttonStyle(UfuqPrimaryButtonStyle())
                            .disabled(publishing || editor.saving || !authorized || publishIssue != nil)
                    }
            }
            .toolbar { Button("Done") { preview = false }.disabled(publishing) }
        }.interactiveDismissDisabled(publishing)
    }
    private func validation(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill").font(.subheadline)
            .foregroundStyle(UfuqTheme.destructive).fixedSize(horizontal: false, vertical: true)
    }
    private func saveStatus(now: Date) -> String {
        if uploadingImage { return "Uploading image…" }
        if editor.saving { return "Saving…" }
        if editor.dirty { return editor.error == nil ? "Unsaved changes" : "Not saved · Retry below" }
        guard let saved = editor.savedAt else { return "Not saved yet" }
        let minutes = max(0, Int(now.timeIntervalSince(saved) / 60))
        return minutes == 0 ? "Saved just now" : "Saved \(minutes) min ago"
    }
    private func updateExitGuard() {
        exitGuard.needsWarning = editor.dirty
        exitGuard.saving = editor.saving || publishing || uploadingImage
        exitGuard.discard = { editor.discard() }
    }
    private func save() async {
        guard authorized, let uid = authentication.account?.id else { return }
        focused = nil
        if await editor.save(uid: uid) {
            onSaved()
            if !editor.dirty, !uploadingImage, authentication.account?.id == uid {
                showSuccess("Opportunity draft saved")
                dismiss()
            }
        }
        updateExitGuard()
    }
    private func publish() async {
        guard authorized, let uid = authentication.account?.id, !publishing, !uploadingImage else { return }
        publishing = true; updateExitGuard()
        defer { publishing = false; updateExitGuard() }
        guard await editor.save(uid: uid), !editor.dirty, let record = editor.record else { return }
        do {
            try await OpportunityPostingService().transition(record, action: "publish", uid: uid)
            editor.record?.status = .published
            onSaved()
            preview = false
            showSuccess("Opportunity published")
        } catch { editor.error = error.localizedDescription }
    }
}

extension SkillCluster {
    var postingTitle: String {
        switch self {
        case .communication: "Communication"
        case .teamwork: "Teamwork"
        case .problemSolving: "Problem solving"
        case .planningAndOrganization: "Planning and organization"
        case .learning: "Learning"
        case .initiativeAndEnterprise: "Initiative and enterprise"
        case .selfManagement: "Self-management"
        case .technology: "Technology"
        }
    }
}

private struct OpportunityDateInput: View {
    let title: String
    @Binding var value: Date?
    @State private var choosing = false
    @State private var selection = Date()
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            Button {
                selection = value ?? Date()
                choosing = true
            } label: {
                HStack(spacing: UfuqTheme.compactSpacing) {
                    Text(value?.formatted(.dateTime.day().month(.abbreviated).year()) ?? "Choose date")
                    Spacer(minLength: 0)
                    Image(systemName: "calendar")
                        .foregroundStyle(UfuqTheme.action)
                        .accessibilityHidden(true)
                }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .padding(.horizontal, 12)
                    .ufuqGlass(radius: 12)
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(choosing ? UfuqTheme.action : UfuqTheme.border, lineWidth: choosing ? 2 : 1) }
            }.accessibilityLabel(title)
                .accessibilityValue(value?.formatted(.dateTime.day().month(.wide).year()) ?? "Not set")
        }.frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $choosing) {
            NavigationStack {
                DatePicker(title, selection: $selection, displayedComponents: .date)
                    .datePickerStyle(.graphical).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { WorkspaceBackground() }
                    .navigationTitle(title.capitalized).navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Set date") { value = Calendar.current.startOfDay(for: selection); choosing = false }
                        }
                    }
            }.tint(UfuqTheme.action).presentationDetents([.medium, .large])
        }
    }
}
