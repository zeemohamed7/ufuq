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
    @State private var showingEditProfile = false
    @State private var showingAppearance = false

    init(account: UserAccount) {
        _viewModel = State(initialValue: ProfileViewModel(account: account))
    }

    var body: some View {
        WorkspacePage(title: "Profile") {
            header
            statusCard
            readyMenu
                .padding(.top, UfuqTheme.contentSpacing)
            opportunitiesMenu
                .padding(.top, UfuqTheme.contentSpacing)
            settingsMenu
                .padding(.top, UfuqTheme.contentSpacing)
            if assignedRoles.count > 1 { rolesCard }
            if let error = authentication.errorMessage { errorCard(error) }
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
        .navigationDestination(isPresented: $showingEditProfile) {
            EditProfileView(viewModel: viewModel)
        }
        .sheet(isPresented: $showingAppearance) { AppearancePickerSheet() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            ProfileIdentityHeader(
                account: authentication.account ?? viewModel.account,
                details: [viewModel.profile?.programme ?? ""],
                onEditProfile: { showingEditProfile = true },
                onEditName: {
                    guard !savingName else { return }
                    proposedName = viewModel.account.displayName
                    editingName = true
                }
            )
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: UfuqTheme.contentSpacing) {
                    aboutMe
                    profileLinks.fixedSize()
                }
                VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                    aboutMe
                    profileLinks
                }
            }
        }
    }

    @ViewBuilder
    private var aboutMe: some View {
        if let introduction = viewModel.profile?.introduction,
           !introduction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("About me").font(.subheadline.weight(.semibold))
                Text(introduction).font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private struct LinkItem: Identifiable {
        let id: String        // also the button title
        let asset: String
        let url: URL
    }

    private var linkItems: [LinkItem] {
        var items: [LinkItem] = []
        if let text = viewModel.profile?.githubURL, let url = URL(string: text), url.scheme == "https" {
            items.append(LinkItem(id: "GitHub", asset: "ProfileLink-github", url: url))
        }
        if let text = viewModel.profile?.linkedInURL, let url = URL(string: text), url.scheme == "https" {
            items.append(LinkItem(id: "LinkedIn", asset: "ProfileLink-linkedin", url: url))
        }
        return items
    }

    @ViewBuilder
    private var profileLinks: some View {
        if !linkItems.isEmpty {
            HStack(spacing: 0) {
                ForEach(linkItems) { item in
                    Link(destination: item.url) {
                        Image(item.asset)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                            .foregroundStyle(UfuqTheme.ink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(item.id) profile")
                }
            }
        }
    }

    // MARK: - Loading / error / "not set up yet" states

    @ViewBuilder
    private var statusCard: some View {
        switch viewModel.state {
        case .loading:
            UfuqLoadingView("Loading profile…").frame(maxWidth: .infinity)
        case .failed(let message):
            UfuqCard {
                Label("Unable to load your profile", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(message).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                Button("Retry") { Task { await viewModel.load() } }
                    .buttonStyle(WorkspaceActionStyle())
            }
        case .loaded:
            if viewModel.profile == nil {
                UfuqCard {
                    Label("Profile not set up yet", systemImage: "person.crop.circle.badge.questionmark")
                        .font(.headline)
                    Text("Your student profile has not been created yet.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
    }
    // MARK: - Menu cards
    private var readyMenu: some View {
        menuGroup {
            menuRow("CV & preparation checklist", symbol: "doc.text") {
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
        menuGroup {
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

    private var settingsMenu: some View {
        menuGroup {
            appearanceMenu
            Divider()
            signOutCard
        }
    }

    private var appearanceMenu: some View {
        VStack(spacing: 0) {
            Button {
                showingAppearance = true
            } label: {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: colorScheme == .light ? "sun.max" : "moon")
                        .foregroundStyle(UfuqTheme.action)
                        .font(.title3)
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    Text("Appearance")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: UfuqTheme.compactSpacing)
                    Text(appearance.title).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(UfuqTheme.secondaryText)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.vertical, 4)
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
                    .font(.title3)
                    .foregroundStyle(UfuqTheme.action)
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.medium))
                Spacer(minLength: UfuqTheme.compactSpacing)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(UfuqTheme.secondaryText)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private func menuGroup<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, UfuqTheme.contentSpacing)
            .padding(.vertical, 4)
            .ufuqGlass(radius: 16)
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
            Text(error).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            Text("Try the action again. Contact your coordinator if the problem continues.")
                .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
        }
    }

    private var signOutCard: some View {
        VStack(spacing: 0) {
            Button(role: .destructive) {
                authentication.signOut()
            } label: {
                HStack(spacing: UfuqTheme.contentSpacing) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.title3)
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    Text("Sign out").font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(UfuqTheme.destructive)
        }

    }


}
