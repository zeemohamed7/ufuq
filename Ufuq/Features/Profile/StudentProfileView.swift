import SwiftUI
import UfuqModels

struct StudentProfileView: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.colorScheme) private var colorScheme
    @State private var viewModel: ProfileViewModel
    @AppStorage(AppearancePreference.storageKey)
    private var appearanceRawValue = AppearancePreference.defaultValue.rawValue
    @State private var editingName = false
    @State private var proposedName = ""
    @State private var savingName = false
    @State private var nameError: String?
    @State private var showingAppearance = false

    init(account: UserAccount) {
        _viewModel = State(initialValue: ProfileViewModel(account: account))
    }

    var body: some View {
        WorkspacePage(title: "Profile") {
            header
            statusCard
            actionTiles
            readyMenu
            opportunitiesMenu
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                sectionLabel("Settings")
                appearanceMenu
            }
            if assignedRoles.count > 1 { rolesCard }
            if let error = authentication.errorMessage { errorCard(error) }
            signOutCard
        }
        .task { await viewModel.load() }
        .alert("Edit name", isPresented: $editingName) {
            TextField("Display name", text: $proposedName).textContentType(.name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                savingName = true
                Task {
                    defer { savingName = false }
                    do {
                        try await authentication.updateStudentName(proposedName)
                        if let account = authentication.account, account.id == viewModel.account.id {
                            viewModel.refreshName(account.displayName)
                        }
                    } catch { nameError = error.localizedDescription }
                }
            }
        } message: {
            Text("Your coordinator and assigned supervisors will see this name.")
        }
        .alert("Couldn’t save name", isPresented: Binding(
            get: { nameError != nil }, set: { if !$0 { nameError = nil } }
        )) { Button("OK") {} } message: { Text(nameError ?? "") }
        .sheet(isPresented: $showingAppearance) { AppearancePickerSheet() }
    }

    // MARK: - Header (avatar, name, email, "ID · Programme")

    private var header: some View {
        VStack(spacing: UfuqTheme.compactSpacing) {
            ZStack {
                Circle().fill(colorScheme == .dark ? UfuqTheme.surface : UfuqTheme.accent.opacity(0.22))
                Circle().strokeBorder(UfuqTheme.accent.opacity(0.6), lineWidth: 2)
                Text(viewModel.initials).font(.title.bold())
            }
            .frame(width: 88, height: 88)
            .accessibilityHidden(true)

            HStack(spacing: 4) {
                // Same width as the pencil button, so the name stays centred.
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                Text(viewModel.account.displayName)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Button {
                    proposedName = viewModel.account.displayName
                    editingName = true
                } label: {
                    Group {
                        if savingName { ProgressView() } else { Image(systemName: "pencil") }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                }
                .foregroundStyle(UfuqTheme.action)
                .disabled(savingName)
                .accessibilityLabel("Edit name")
            }

            if let programme = viewModel.profile?.programme, !programme.isEmpty {
                Text(programme)
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.ink.opacity(0.75))
                    .multilineTextAlignment(.center)
            }
            Text(detailLine)
                .font(.subheadline)
                .foregroundStyle(UfuqTheme.ink.opacity(0.65))
                .multilineTextAlignment(.center)
            profileLinks
        }
        .frame(maxWidth: .infinity)
    }

    private var detailLine: String {
        [viewModel.profile?.studentNumber, viewModel.account.email]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
    // MARK: - Action tiles

    private var cvDetail: String {
        viewModel.profile?.cv == nil ? "Not uploaded yet" : "Uploaded"
    }

    private var actionTiles: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            NavigationLink {
                EditProfileView(viewModel: viewModel)
            } label: {
                actionTile("Edit profile", detail: "Skills, goals, links",
                           symbol: "person.crop.circle.badge.checkmark", prominent: true)
            }
            .buttonStyle(.plain)

            NavigationLink {
                CVDocumentView(viewModel: viewModel)
            } label: {
                actionTile("My CV", detail: cvDetail, symbol: "doc.text", prominent: false)
            }
            .buttonStyle(.plain)
        }
    }

    private func actionTile(_ title: String, detail: String, symbol: String, prominent: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.title3)
            Spacer(minLength: 0)
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.caption).opacity(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .padding(UfuqTheme.contentSpacing)
        .foregroundStyle(prominent ? UfuqTheme.onAction : UfuqTheme.ink)
        .background(prominent ? UfuqTheme.action : UfuqTheme.surface, in: shape)
        .overlay(shape.strokeBorder(UfuqTheme.border, lineWidth: prominent ? 0 : 1))
        .contentShape(shape)
    }
    
    private struct LinkItem: Identifiable {
        let id: String        // also the button title
        let symbol: String
        let url: URL
    }

    private var linkItems: [LinkItem] {
        var items: [LinkItem] = []
        if let text = viewModel.profile?.githubURL, let url = URL(string: text), url.scheme == "https" {
            items.append(LinkItem(id: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", url: url))
        }
        if let text = viewModel.profile?.linkedInURL, let url = URL(string: text), url.scheme == "https" {
            items.append(LinkItem(id: "LinkedIn", symbol: "link", url: url))
        }
        return items
    }

    @ViewBuilder
    private var profileLinks: some View {
        if !linkItems.isEmpty {
            HStack(spacing: UfuqTheme.contentSpacing) {
                ForEach(linkItems) { item in
                    Link(destination: item.url) {
                        Label(item.id, systemImage: item.symbol)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(UfuqTheme.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(UfuqTheme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(UfuqTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, UfuqTheme.compactSpacing)
        }
    }

    // MARK: - Loading / error / "not set up yet" states

    @ViewBuilder
    private var statusCard: some View {
        switch viewModel.state {
        case .loading:
            ProgressView("Loading profile…").frame(maxWidth: .infinity)
        case .failed(let message):
            UfuqCard {
                Label("Unable to load your profile", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(message).font(.subheadline).foregroundStyle(.secondary)
                Button("Retry") { Task { await viewModel.load() } }
                    .buttonStyle(WorkspaceActionStyle())
            }
        case .loaded:
            if viewModel.profile == nil {
                UfuqCard {
                    Label("Profile not set up yet", systemImage: "person.crop.circle.badge.questionmark")
                        .font(.headline)
                    Text("Your student profile has not been created yet.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
    // MARK: - Menu cards
    private var readyMenu: some View {
        menuGroup("Get ready") {
            menuRow("CV preparation checklist", symbol: "checklist") {
                CVChecklistView(viewModel: viewModel)
            }
            Divider()
            menuRow("Launch checklist", symbol: "checklist.checked") {
                LaunchChecklistView(viewModel: viewModel)
            }
            Divider()
            menuRow("Skills", symbol: "sparkles") {
                SkillsView(viewModel: viewModel)
            }
        }
    }

    private var opportunitiesMenu: some View {
        menuGroup("Opportunities") {
            menuRow("My applications", symbol: "doc.text.magnifyingglass") {
                ApplicationsView()
            }
            Divider()
            menuRow("Recommendations", symbol: "sparkle.magnifyingglass") {
                RecommendationsView(account: viewModel.account, profile: viewModel.profile)
            }
        }
    }
    
    private var appearance: AppearancePreference {
        AppearancePreference(rawValue: appearanceRawValue) ?? .defaultValue
    }

    private var appearanceMenu: some View {
        UfuqCard {
            Button {
                showingAppearance = true
            } label: {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: colorScheme == .light ? "sun.max" : "moon")
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    Text("Appearance · \(appearance.summaryLabel(systemScheme: colorScheme))")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: UfuqTheme.compactSpacing)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func menuRow<Destination: View>(
        _ title: String,
        symbol: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: UfuqTheme.contentSpacing) {
                Image(systemName: symbol)
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.medium))
                Spacer(minLength: UfuqTheme.compactSpacing)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(UfuqTheme.ink.opacity(0.65))
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
    
    private func menuGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            sectionLabel(title)
            UfuqCard {
                VStack(spacing: 0) { content() }
            }
        }
    }

    // MARK: - Preserved account features (roles, errors, sign out)

    private var assignedRoles: [UserRole] {
        Array(Set(viewModel.account.roles)).sorted { $0.rawValue < $1.rawValue }
    }

    private var rolesCard: some View {
        UfuqCard {
            Text("Assigned roles").font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(assignedRoles, id: \.self) { role in
                Button {
                    authentication.selectRole(role)
                } label: {
                    HStack(spacing: UfuqTheme.contentSpacing) {
                        Text(role.title).font(.subheadline)
                        Spacer(minLength: UfuqTheme.compactSpacing)
                        if authentication.role == role {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(authentication.role == role ? "Selected" : "Not selected")
            }
        }
    }

    private func errorCard(_ error: String) -> some View {
        UfuqCard {
            Label("Unable to complete the account action", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(error).font(.subheadline).foregroundStyle(.secondary)
            Text("Try the action again. Contact your coordinator if the problem continues.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var signOutCard: some View {
        UfuqCard {
            Button(role: .destructive) {
                authentication.signOut()
            } label: {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    Text("Sign out").font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(UfuqTheme.destructive)
        }
    }
}
