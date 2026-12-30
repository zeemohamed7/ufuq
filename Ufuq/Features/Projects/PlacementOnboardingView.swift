import SwiftUI
import UfuqModels

struct PlacementOnboardingView: View {
    let project: Project
    let onStart: (Project) -> Void

    private struct SupervisorSummary: Identifiable {
        let id: String
        let name: String
    }

    @Environment(AuthenticatedSession.self) private var authentication
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var passOpened = false
    @State private var routeProgress: CGFloat = 0
    @State private var opportunity: Opportunity?
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var loadingPreview = true
    @State private var opportunityError: String?
    @State private var journeyError: String?
    @State private var saving = false
    @State private var saveError: String?
    @State private var loadID = UUID()

    private var firstName: String? {
        guard let account = authentication.account,
              account.displayName.caseInsensitiveCompare(account.email) != .orderedSame else { return nil }
        return account.displayName.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    private var supervisors: [SupervisorSummary] {
        Array(Set(project.supervisorIDs)).sorted().map { id in
            let name = project.supervisorDisplayName(for: id) ?? "Assigned supervisor"
            return SupervisorSummary(id: id, name: name)
        }
    }

    struct PlacementJourneyEntryView: View {
        private enum EntryState {
            case checking
            case onboarding
            case journey
            case unavailable
            case failed(String)
        }

        let project: Project
        var presentation: WorkspacePresentation = .pushed
        @Environment(AuthenticatedSession.self) private var authentication
        @State private var state: EntryState = .checking
        @State private var checkedAccountID: String?

        var body: some View {
            Group {
                if let accountID = authentication.account?.id,
                   authentication.role == .student,
                   checkedAccountID == accountID {
                    switch state {
                    case .checking:
                        loadingView
                    case .onboarding:
                        PlacementOnboardingView(project: project) { _ in
                            state = .journey
                        }
                    case .journey:
                        JourneyMilestonesView(project: project, presentation: presentation)
                    case .unavailable:
                        ContentUnavailableView(
                            "Placement Unavailable",
                            systemImage: "folder.badge.questionmark",
                            description: Text("This project is no longer assigned to your active CLP cohort.")
                        )
                    case .failed(let message):
                        ContentUnavailableView("Unable to Check Placement", systemImage: "exclamationmark.triangle",
                                               description: Text(message))
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(UfuqPrimaryButtonStyle())
                    }
                } else {
                    loadingView
                }
            }
            .task(id: "\(project.id)/\(authentication.account?.id ?? "")/\(authentication.role?.rawValue ?? "")") {
                await load()
            }
        }

        private var loadingView: some View {
            ZStack {
                WorkspaceBackground()
                UfuqPageLoadingView()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading placement")
            }

        }

        @MainActor private func load() async {
            guard let account = authentication.account, authentication.role == .student else { return }
            checkedAccountID = nil
            state = .checking
            do {
                let projects = try await FirebaseProjectService().projects(uid: account.id, role: .student)
                guard !Task.isCancelled, authentication.account?.id == account.id,
                      authentication.role == .student else { return }
                guard let current = projects.first(where: { $0.id == project.id }),
                      current.studentIDs.contains(account.id) else {
                    state = .unavailable
                    checkedAccountID = account.id
                    return
                }
                guard current.status == .active else {
                    state = .journey
                    checkedAccountID = account.id
                    return
                }
                let acknowledged = try await FirebasePlacementOnboardingService()
                    .acknowledgedProjectIDs(uid: account.id)
                guard !Task.isCancelled, authentication.account?.id == account.id,
                      authentication.role == .student else { return }
                state = acknowledged.contains(project.id) ? .journey : .onboarding
                checkedAccountID = account.id
            } catch {
                guard !Task.isCancelled, authentication.account?.id == account.id,
                      authentication.role == .student else { return }
                state = .failed(error.localizedDescription)
                checkedAccountID = account.id
            }
        }
    }

    private var firstApplicableStage: JourneyTimeline.Node? {
        timeline.nodes.first { $0.milestone != nil && $0.milestone?.status != .notApplicable }
    }

    var body: some View {
        ZStack {
            WorkspaceBackground()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                        hero
                        placementDetails
                        supervisorDetails
                        journeyPreview
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 650)
                    .frame(maxWidth: .infinity)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    actionFooter
                }
            }
        }
        .foregroundStyle(UfuqTheme.ink)
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(project.id)/\(project.journeyTemplateID)/\(authentication.account?.id ?? "")") {
            await loadPreview()
        }
        .task(id: loadingPreview) {
            guard !loadingPreview, !passOpened else { return }
            guard !reduceMotion, scenePhase == .active else {
                passOpened = true; routeProgress = 1; return
            }
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            withAnimation(.easeOut(duration: 0.45)) { passOpened = true }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            withAnimation(.easeInOut(duration: 0.9)) { routeProgress = 1 }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { passOpened = true; routeProgress = 1 }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { passOpened = true; routeProgress = 1 }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 10) {
                    if let firstName {
                        Text("Welcome, \(firstName)")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.gold)
                    }
                    Text("Your next chapter.").font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: .topTrailing) {
                    JourneyPlanetArtwork(asset: "JourneyLaunch", showsOrbit: true)
                        .frame(width: 100, height: 100)
                    Image(systemName: "sparkles").font(.title3)
                        .foregroundStyle(UfuqTheme.action).offset(x: 2, y: -2)
                }
                .accessibilityHidden(true)
            }
            Text("Your placement is ready for boarding.")
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(UfuqTheme.spacing)
        .ufuqGlass(tint: UfuqTheme.accent.opacity(0.1))
    }

    private var placementDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("CLP · Boarding pass", systemImage: "ticket")
                    .font(.caption.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                Spacer()
                Image(systemName: "paperplane.fill")
                    .foregroundStyle(UfuqTheme.action).accessibilityHidden(true)
            }
            HStack(alignment: .top, spacing: 10) {
                opportunityImage
                VStack(alignment: .leading, spacing: 6) {
                    Text(project.title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if let organization = opportunity?.organizationName.trimmingCharacters(in: .whitespacesAndNewlines),
                       !organization.isEmpty {
                        Text(organization).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                }
                Spacer(minLength: 0)
            }
            if let opportunity {
                JourneyTicketDivider(verticalPadding: 2)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    if !opportunity.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Label(opportunity.location, systemImage: "mappin.and.ellipse")
                    }
                    Label(opportunity.arrangement == .onsite ? "On-site" : opportunity.arrangement.rawValue.capitalized,
                          systemImage: "laptopcomputer")
                }
                .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                if opportunity.startDate != nil || opportunity.endDate != nil {
                    placementTimeline(opportunity)
                }
            } else if opportunityError != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Some placement details couldn't load.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(UfuqTheme.secondaryText)
                    Button("Retry placement details") { Task { await loadPreview() } }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ufuqGlass()
        .rotation3DEffect(.degrees(passOpened || reduceMotion ? 0 : -14), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.35)
        .opacity(passOpened || reduceMotion ? 1 : 0.35)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var opportunityImage: some View {
        if let url = opportunity?.coverImage?.secureURL, url.scheme == "https" {
            UfuqRemoteImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    imagePlaceholder
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel("Placement cover image")
        } else {
            imagePlaceholder
        }
    }

    private var imagePlaceholder: some View {
        Image(systemName: "building.2.crop.circle")
            .font(.title3)
            .foregroundStyle(UfuqTheme.action)
            .frame(width: 44, height: 44)
            .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }

    private var supervisorDetails: some View {
        UfuqGlassCard {
            Label("Your supervisor", systemImage: "person.crop.circle.badge.checkmark")
                .font(.headline).foregroundStyle(UfuqTheme.action)
                .accessibilityAddTraits(.isHeader)
            if supervisors.isEmpty {
                Text("Your coordinator will assign your supervisor here.")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            } else {
                ForEach(supervisors, id: \.id) { supervisor in
                    HStack(spacing: 12) {
                        UserAvatar(userID: supervisor.id, name: supervisor.name, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(supervisor.name).font(.subheadline.weight(.semibold))
                            Text("Academic Supervisor")
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }

                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var journeyPreview: some View {
        UfuqGlassCard {
            HStack(alignment: .firstTextBaseline) {
                Text("Your flight plan")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !timeline.nodes.isEmpty {
                    Text("\(timeline.nodes.count) \(timeline.nodes.count == 1 ? "stage" : "stages")")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(UfuqTheme.action.opacity(0.1), in: Capsule())
                }
            }
            if loadingPreview {
                UfuqPageLoadingView("Loading your Journey…")
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else if let journeyError {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Journey preview unavailable", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    Text(journeyError).font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                    Button("Retry preview") { Task { await loadPreview() } }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            } else if timeline.nodes.isEmpty {
                Text("Journey milestones aren't available yet. You can still start your journey.")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
            } else {
                if let stage = firstApplicableStage {
                    FirstStageBoardingRoute(node: stage, progress: reduceMotion ? 1 : routeProgress)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("First applicable milestone")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UfuqTheme.secondaryText)
                        Text(stage.title ?? stage.stage.workspaceTitle)
                            .font(.subheadline.weight(.semibold))
                        if let dueDate = stage.dueDate {
                            Text("Due \(dueDate.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }
                } else {
                    Text("Milestone assignments aren't available yet. You can still start your journey.")
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
    }

    private var actionFooter: some View {
        VStack(spacing: 8) {
            if let saveError {
                Text(saveError)
                    .font(.footnote)
                    .foregroundStyle(UfuqTheme.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Retry acknowledgement") { Task { await startJourney() } }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(saving)
            }
            Button {
                Task { await startJourney() }
            } label: {
                HStack(spacing: 8) {
                    if saving { ProgressView().tint(UfuqTheme.onAction) }
                    Text(saving ? "Starting…" : "Start my journey")
                    if !saving { Image(systemName: "paperplane.fill").accessibilityHidden(true) }
                }
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(saving)
            .accessibilityHint("Save this placement welcome and open your CLP Journey")
        }
        .padding(12)
        .ufuqGlass(radius: 24)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .frame(maxWidth: 650)
        .frame(maxWidth: .infinity)
    }

    private var durationText: String? {
        guard let start = opportunity?.startDate, let end = opportunity?.endDate, end > start,
              let days = Calendar.current.dateComponents([.day], from: start, to: end).day,
              days > 0 else { return nil }
        let weeks = days / 7
        let remainingDays = days % 7
        if weeks == 0 { return "\(days) \(days == 1 ? "day" : "days")" }
        if remainingDays == 0 { return "\(weeks) \(weeks == 1 ? "week" : "weeks")" }
        return "\(weeks) \(weeks == 1 ? "week" : "weeks"), \(remainingDays) \(remainingDays == 1 ? "day" : "days")"
    }

    private func placementTimeline(_ opportunity: Opportunity) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(UfuqTheme.action).frame(width: 8, height: 8)
                Capsule().fill(UfuqTheme.action.opacity(0.25)).frame(height: 1)
                Image(systemName: "paperplane.fill").font(.caption).foregroundStyle(UfuqTheme.action)
                Capsule().fill(UfuqTheme.action.opacity(0.25)).frame(height: 1)
                Circle().strokeBorder(UfuqTheme.action, lineWidth: 2).frame(width: 8, height: 8)
            }
            .accessibilityHidden(true)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                placementDate("Starts", opportunity.startDate)
                placementDate("Finishes", opportunity.endDate, trailing: !typeSize.isAccessibilitySize)
            }
            if let duration = durationText {
                Label(duration, systemImage: "clock")
                    .font(.caption.weight(.medium)).foregroundStyle(UfuqTheme.action)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(UfuqTheme.action.opacity(0.1), in: Capsule())
            }
        }
    }

    private func placementDate(_ label: String, _ date: Date?, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            Text(date?.formatted(date: .abbreviated, time: .omitted) ?? "To be confirmed")
                .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
        .multilineTextAlignment(trailing ? .trailing : .leading)
        .accessibilityElement(children: .combine)
    }

    @MainActor private func loadPreview() async {
        let requestID = UUID()
        loadID = requestID
        loadingPreview = true
        opportunityError = nil
        journeyError = nil
        opportunity = nil
        timeline = JourneyTimeline(milestones: [])
        defer { if loadID == requestID { loadingPreview = false } }

        guard let account = authentication.account, authentication.role == .student else {
            journeyError = "Sign in as a student to load your placement preview."
            return
        }

        let placementService = FirebasePlacementOnboardingService()
        do {
            opportunity = try await placementService.opportunity(for: project)
        } catch {
            guard !Task.isCancelled, loadID == requestID,
                  authentication.account?.id == account.id else { return }
            opportunityError = error.localizedDescription
        }

        do {
            timeline = try await FirebaseProjectService().journey(project: project, uid: account.id, role: .student)
        } catch {
            guard !Task.isCancelled, loadID == requestID,
                  authentication.account?.id == account.id else { return }
            journeyError = error.localizedDescription
        }
    }

    @MainActor private func startJourney() async {
        guard !saving else { return }
        guard let account = authentication.account, authentication.role == .student else {
            saveError = "Sign in as a student to acknowledge this placement."
            return
        }
        saving = true
        saveError = nil
        defer { saving = false }
        do {
            try await FirebasePlacementOnboardingService().acknowledge(project: project, uid: account.id)
            guard !Task.isCancelled, authentication.account?.id == account.id,
                  authentication.role == .student else { return }
            onStart(project)
        } catch {
            saveError = error.localizedDescription
        }
    }
}
