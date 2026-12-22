import SwiftUI
import UfuqModels

struct PlacementOnboardingView: View {
    let project: Project
    let onStart: (Project) -> Void

    private struct SupervisorSummary: Identifiable {
        let id: String
        let name: String
        let initials: String
    }

    @Environment(AuthenticatedSession.self) private var authentication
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
            let initials = name.split(whereSeparator: \.isWhitespace).prefix(2)
                .compactMap(\.first).map(String.init).joined()
            return SupervisorSummary(id: id, name: name,
                                     initials: initials.isEmpty ? "AS" : initials.uppercased())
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
                        JourneyMilestonesView(project: project, presentation: .pushed)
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
                ProgressView("Checking your placement…")
                    .foregroundStyle(UfuqTheme.ink)
            }
            .preferredColorScheme(.dark)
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
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(project.id)/\(project.journeyTemplateID)/\(authentication.account?.id ?? "")") {
            await loadPreview()
        }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                if let firstName {
                    Text("Welcome, \(firstName)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UfuqTheme.gold)
                }
                Text("Your placement awaits")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Here's everything you need to begin your CLP journey.")
                    .font(.subheadline)
                    .foregroundStyle(JourneyAppearance.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(UfuqTheme.action.opacity(0.13)).frame(width: 108, height: 108)
                Image("JourneyLaunch")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 86, height: 86)
                Image("JourneyOrbit")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .offset(x: 38, y: -38)
            }
            .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
    }

    private var placementDetails: some View {
        UfuqCard {
            HStack(alignment: .top, spacing: 14) {
                opportunityImage
                VStack(alignment: .leading, spacing: 6) {
                    Text(project.title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if let organization = opportunity?.organizationName.trimmingCharacters(in: .whitespacesAndNewlines),
                       !organization.isEmpty {
                        Text(organization).font(.subheadline).foregroundStyle(JourneyAppearance.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            if let opportunity {
                VStack(alignment: .leading, spacing: 10) {
                    if !opportunity.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        detailRow("Location", value: opportunity.location, symbol: "mappin.and.ellipse")
                    }
                    detailRow("Work arrangement", value: opportunity.arrangement.rawValue.capitalized,
                              symbol: "laptopcomputer")
                    if let startDate = opportunity.startDate {
                        detailRow("Start date", value: startDate.formatted(date: .abbreviated, time: .omitted),
                                  symbol: "calendar")
                    }
                    if let endDate = opportunity.endDate {
                        detailRow("End date", value: endDate.formatted(date: .abbreviated, time: .omitted),
                                  symbol: "calendar")
                    }
                    if let duration = durationText {
                        detailRow("Duration", value: duration, symbol: "clock")
                    }
                }
            } else if opportunityError != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Some placement details couldn't load.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(JourneyAppearance.muted)
                    Button("Retry placement details") { Task { await loadPreview() } }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var opportunityImage: some View {
        if let url = opportunity?.coverImage?.secureURL, url.scheme == "https" {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    imagePlaceholder
                }
            }
            .frame(width: 68, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .accessibilityLabel("Placement cover image")
        } else {
            imagePlaceholder
        }
    }

    private var imagePlaceholder: some View {
        Image(systemName: "building.2.crop.circle")
            .font(.title)
            .foregroundStyle(UfuqTheme.action)
            .frame(width: 68, height: 68)
            .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            .accessibilityHidden(true)
    }

    private var supervisorDetails: some View {
        UfuqCard {
            Text("Your supervisor")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if supervisors.isEmpty {
                Text("Your coordinator will assign a supervisor soon.")
                    .font(.subheadline)
                    .foregroundStyle(JourneyAppearance.muted)
            } else {
                ForEach(supervisors, id: \.id) { supervisor in
                    HStack(spacing: 12) {
                        Text(supervisor.initials)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UfuqTheme.onAction)
                            .frame(width: 44, height: 44)
                            .background(UfuqTheme.action, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(supervisor.name).font(.subheadline.weight(.semibold))
                            Text("Academic Supervisor")
                                .font(.caption)
                                .foregroundStyle(JourneyAppearance.muted)
                        }
                    }

                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var journeyPreview: some View {
        UfuqCard {
            HStack(alignment: .firstTextBaseline) {
                Text("Your Journey")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !timeline.nodes.isEmpty {
                    Text("\(timeline.nodes.count) \(timeline.nodes.count == 1 ? "stage" : "stages")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(JourneyAppearance.muted)
                }
            }
            if loadingPreview {
                ProgressView("Loading your Journey…")
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else if let journeyError {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Journey preview unavailable", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    Text(journeyError).font(.footnote).foregroundStyle(JourneyAppearance.muted)
                    Button("Retry preview") { Task { await loadPreview() } }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            } else if timeline.nodes.isEmpty {
                Text("Journey milestones aren't available yet. You can still start your journey.")
                    .font(.subheadline)
                    .foregroundStyle(JourneyAppearance.muted)
            } else {
                JourneyPlanetarySummary(timeline: timeline)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Your Journey")
                    .accessibilityValue("\(timeline.nodes.count) stages")
                if let stage = firstApplicableStage {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("First applicable milestone")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(JourneyAppearance.muted)
                        Text(stage.title ?? stage.stage.workspaceTitle)
                            .font(.subheadline.weight(.semibold))
                        if let dueDate = stage.dueDate {
                            Text("Due \(dueDate.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(JourneyAppearance.muted)
                        }
                    }
                } else {
                    Text("Milestone assignments aren't available yet. You can still start your journey.")
                        .font(.subheadline)
                        .foregroundStyle(JourneyAppearance.muted)
                }
            }
        }
    }

    private var actionFooter: some View {
        VStack(spacing: 8) {
            if let saveError {
                Text(saveError)
                    .font(.footnote)
                    .foregroundStyle(.red)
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
                    Text("Start my journey →")
                }
            }
            .buttonStyle(UfuqPrimaryButtonStyle())
            .disabled(saving)
            .accessibilityHint("Save this placement welcome and open your CLP Journey")
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 650)
        .frame(maxWidth: .infinity)
        .background(UfuqTheme.background.opacity(0.96))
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

    private func detailRow(_ title: String, value: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(JourneyAppearance.muted)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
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
