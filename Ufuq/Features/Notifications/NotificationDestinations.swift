import FirebaseFirestore
import SwiftUI
import UfuqModels

struct PublisherResponseDestination: View {
    @State private var store: PublisherApplicationsViewModel
    @State private var loaded = false
    let applicationID: String

    init(account: UserAccount, applicationID: String) {
        _store = State(initialValue: PublisherApplicationsViewModel(account: account))
        self.applicationID = applicationID
    }

    var body: some View {
        Group {
            if loaded {
                PublisherApplicationDetailView(store: store, applicationID: applicationID)
            } else if let error = store.errorMessage {
                NotificationDestinationErrorView(
                    title: "Unable to Load Application",
                    message: error,
                    retry: { Task { await load() } }
                )
            } else {
                UfuqLoadingView("Loading application…")
            }
        }
        .task { await load() }
    }

    private func load() async {
        await store.load()
        loaded = store.errorMessage == nil
    }
}

struct ProjectNotificationDestination: View {
    let account: UserAccount
    let role: UserRole
    let projectID: String

    @State private var project: Project?
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var selectedMilestone: Milestone?

    var body: some View {
        Group {
            if loading && project == nil {
                UfuqLoadingView("Loading project…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, project == nil {
                NotificationDestinationErrorView(
                    title: "Unable to Load Project",
                    message: errorMessage,
                    retry: { Task { await load() } }
                )
            } else if let project {
                if role == .student {
                    JourneyMilestonesView(project: project, presentation: .pushed)
                } else {
                    staffProjectBody(project)
                }
            }
        }
        .task(id: "\(projectID):\(account.id):\(role.rawValue)") { await load() }
        .sheet(item: $selectedMilestone) { milestone in
            if let project {
                WorkspaceMilestonesPreview(
                    project: project,
                    milestones: [milestone],
                    timeline: timeline
                )
            }
        }
    }

    private func staffProjectBody(_ project: Project) -> some View {
        WorkspacePage(title: "Project Updates") {
            UfuqCard {
                Text(project.title)
                    .font(.title3.bold())
                Text("Status: \(project.status.rawValue.capitalized) · Started \(project.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.subheadline)
                    .foregroundStyle(UfuqTheme.secondaryText)
                ProjectSupervisorsView(project: project)
            }

            if role == .coordinator && project.supervisorIDs.isEmpty {
                NavigationLink {
                    SupervisorAssignmentsView()
                } label: {
                    Label("Assign academic supervisor", systemImage: "person.badge.plus")
                }
                .buttonStyle(WorkspaceActionStyle(primary: true))
            }

            if let errorMessage {
                UfuqCard {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
            } else if timeline.milestones.isEmpty {
                UfuqCard {
                    Text("No milestones assigned yet.")
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
            } else {
                WorkspaceSection(title: "Milestones") {
                    ForEach(timeline.milestones) { milestone in
                        let title = timeline.title(for: milestone.stage) ?? milestone.stage.workspaceTitle
                        if role == .supervisor && milestone.status == .pendingReview && milestone.stage.supportsInAppSubmission {
                            NavigationLink {
                                LaunchProposalReviewView(
                                    milestoneID: milestone.id,
                                    title: title,
                                    isReflection: milestone.stage.isBiweeklyReflection,
                                    onReviewed: { await load() }
                                )
                            } label: {
                                milestoneRowCard(milestone, title: title, actionText: "Review submission →")
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                selectedMilestone = milestone
                            } label: {
                                milestoneRowCard(milestone, title: title, actionText: "View stage details")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .refreshable { await load() }
    }

    private func milestoneRowCard(_ milestone: Milestone, title: String, actionText: String) -> some View {
        UfuqCard {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Spacer(minLength: 8)
                Text(milestone.status.workspaceTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
            }
            if let dueAt = milestone.dueAt {
                Text("Due \(dueAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }
            Text(actionText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UfuqTheme.action)
        }
    }

    @MainActor
    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        guard FirebaseBootstrap.status == .ready else {
            errorMessage = "Firebase is not configured."
            return
        }
        do {
            let db = Firestore.firestore()
            let doc = try await db.collection("projects").document(projectID).getDocument(source: .server)
            guard doc.exists else {
                errorMessage = "This project could not be found."
                return
            }
            let loadedProject = try doc.data(as: Project.self)
            guard loadedProject.id == doc.documentID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            guard !Task.isCancelled else { return }
            project = loadedProject
            do {
                let loadedTimeline = try await FirebaseProjectService().journey(
                    project: loadedProject,
                    uid: account.id,
                    role: role
                )
                guard !Task.isCancelled else { return }
                timeline = loadedTimeline
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

struct MilestoneNotificationDestination: View {
    let account: UserAccount
    let role: UserRole
    let recordID: String

    @State private var milestone: Milestone?
    @State private var project: Project?
    @State private var timeline = JourneyTimeline(milestones: [])
    @State private var latestReview: SubmissionReview?
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var showingSubmissionSheet = false

    private var stageTitle: String {
        guard let milestone else { return "Milestone Update" }
        return timeline.title(for: milestone.stage) ?? milestone.stage.workspaceTitle
    }

    private func canSubmitInApp(_ milestone: Milestone) -> Bool {
        role == .student &&
        milestone.stage.supportsInAppSubmission &&
        (milestone.status == .inProgress ||
         milestone.status == .changesRequested ||
         (milestone.stage.isBiweeklyReflection && milestone.status == .upcoming))
    }

    var body: some View {
        Group {
            if loading && milestone == nil {
                UfuqLoadingView("Loading milestone…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, milestone == nil {
                NotificationDestinationErrorView(
                    title: "Unable to Load Milestone",
                    message: errorMessage,
                    retry: { Task { await load() } }
                )
            } else if let milestone, let project {
                if role == .supervisor && milestone.status == .pendingReview && milestone.stage.supportsInAppSubmission {
                    LaunchProposalReviewView(
                        milestoneID: milestone.id,
                        title: stageTitle,
                        isReflection: milestone.stage.isBiweeklyReflection,
                        onReviewed: { await load() }
                    )
                } else {
                    detailPage(milestone: milestone, project: project)
                }
            }
        }
        .task(id: "\(recordID):\(account.id):\(role.rawValue)") { await load() }
        .sheet(isPresented: $showingSubmissionSheet) {
            if let milestone {
                LaunchMilestoneView(milestone: milestone, timeline: timeline, onSubmitted: { await load() })
            }
        }
    }

    private func detailPage(milestone: Milestone, project: Project) -> some View {
        WorkspacePage(title: stageTitle) {
            UfuqGlassCard {
                Text(project.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                Text(stageTitle)
                    .font(.title3.bold())
                Text("Status: \(milestone.status == .approved ? "Approved by supervisor" : milestone.status.workspaceTitle)")
                    .font(.subheadline.weight(.medium))
                if let dueAt = milestone.dueAt {
                    Text("Due \(dueAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
                if !milestone.instructions.isEmpty {
                    Divider()
                    Text(milestone.instructions)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
            }

            if let latestReview {
                UfuqGlassCard {
                    Label(
                        latestReview.decision == .approved ? "Approved by supervisor" : "Changes Requested",
                        systemImage: latestReview.decision == .approved ? "checkmark.circle.fill" : "exclamationmark.circle"
                    )
                    .font(.headline)
                    .foregroundStyle(latestReview.decision == .approved ? UfuqTheme.action : UfuqTheme.destructive)

                    if !latestReview.feedback.isEmpty {
                        Text(latestReview.feedback)
                            .font(.subheadline)
                            .textSelection(.enabled)
                    } else {
                        Text("No additional written feedback was included.")
                            .font(.subheadline)
                            .foregroundStyle(UfuqTheme.secondaryText)
                    }

                    Text("Reviewed \(latestReview.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
            }

            if milestone.stage == .launch || milestone.stage == .landing {
                PartnerMilestoneDecisionStatus(milestoneID: milestone.id)
            }

            if canSubmitInApp(milestone) {
                Button(milestone.status == .changesRequested ? "Revise submission" : "Submit work") {
                    showingSubmissionSheet = true
                }
                .buttonStyle(UfuqPrimaryButtonStyle())
            }

            if role == .student {
                NavigationLink {
                    JourneyMilestonesView(project: project, presentation: .pushed)
                } label: {
                    Text("Open CLP Journey")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .glassControl()
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink {
                    ProjectNotificationDestination(account: account, role: role, projectID: project.id)
                } label: {
                    Text("Open project milestones")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .glassControl()
                }
                .buttonStyle(.plain)
            }
        }
        .refreshable { await load() }
    }

    @MainActor
    private func load() async {
        loading = true
        errorMessage = nil
        latestReview = nil
        defer { loading = false }
        guard FirebaseBootstrap.status == .ready else {
            errorMessage = "Firebase is not configured."
            return
        }
        do {
            let db = Firestore.firestore()
            var milestoneDoc = try await db.collection("milestones").document(recordID).getDocument(source: .server)
            if !milestoneDoc.exists {
                let subDoc = try await db.collection("progressSubmissions").document(recordID).getDocument(source: .server)
                if subDoc.exists,
                   let submission = try? subDoc.data(as: ProgressSubmission.self),
                   submission.id == subDoc.documentID {
                    milestoneDoc = try await db.collection("milestones").document(submission.milestoneID)
                        .getDocument(source: .server)
                }
            }
            guard milestoneDoc.exists else {
                errorMessage = "This milestone could not be found."
                return
            }
            let loadedMilestone = try milestoneDoc.data(as: Milestone.self)
            guard loadedMilestone.id == milestoneDoc.documentID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            let projectDoc = try await db.collection("projects").document(loadedMilestone.projectID)
                .getDocument(source: .server)
            guard projectDoc.exists else {
                errorMessage = "The project for this milestone could not be found."
                return
            }
            let loadedProject = try projectDoc.data(as: Project.self)
            guard loadedProject.id == projectDoc.documentID else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            guard !Task.isCancelled else { return }
            milestone = loadedMilestone
            project = loadedProject

            if let loadedTimeline = try? await FirebaseProjectService().journey(
                project: loadedProject,
                uid: account.id,
                role: role
            ) {
                guard !Task.isCancelled else { return }
                timeline = loadedTimeline
            } else {
                timeline = JourneyTimeline(milestones: [loadedMilestone])
            }

            if role != .industryPartner,
               let sid = milestoneDoc.data()?["currentSubmissionID"] as? String,
               !sid.isEmpty {
                let directDoc = try? await db.collection("submissionReviews").document(sid).getDocument(source: .server)
                if let directDoc, directDoc.exists, let review = try? directDoc.data(as: SubmissionReview.self) {
                    guard !Task.isCancelled else { return }
                    latestReview = review
                } else {
                    let reviewSnap = try? await db.collection("submissionReviews")
                        .whereField("submissionID", isEqualTo: sid)
                        .getDocuments(source: .server)
                    let reviews = reviewSnap?.documents.compactMap { try? $0.data(as: SubmissionReview.self) } ?? []
                    guard !Task.isCancelled else { return }
                    latestReview = reviews.max(by: { $0.createdAt < $1.createdAt })
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

struct OpportunityNotificationDestination: View {
    let opportunityID: String

    @State private var opportunity: Opportunity?
    @State private var loading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if loading && opportunity == nil {
                UfuqLoadingView("Loading opportunity…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let opportunity {
                OpportunityDetailView(opportunity: opportunity, savedStore: nil)
            } else {
                NotificationDestinationErrorView(
                    title: "Opportunity Unavailable",
                    message: errorMessage ?? "This opportunity may have been closed or removed.",
                    retry: { Task { await load() } }
                )
            }
        }
        .task(id: opportunityID) { await load() }
    }

    @MainActor
    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        guard FirebaseBootstrap.status == .ready else {
            errorMessage = "Firebase is not configured."
            return
        }
        do {
            let doc = try await Firestore.firestore().collection("opportunities").document(opportunityID)
                .getDocument(source: .server)
            guard doc.exists else {
                errorMessage = "This opportunity may have been closed or removed."
                return
            }
            let item = try doc.data(as: Opportunity.self)
            guard item.id == doc.documentID else {
                errorMessage = "The opportunity metadata is invalid."
                return
            }
            guard !Task.isCancelled else { return }
            opportunity = item
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

struct CLPStructureNotificationDestination: View {
    let account: UserAccount
    let role: UserRole
    let templateID: String

    @State private var template: JourneyTemplate?
    @State private var cohortLabel: String?
    @State private var programmeName: String?
    @State private var loading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if loading && template == nil {
                UfuqLoadingView("Loading CLP structure…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let template {
                structureBody(template)
            } else {
                NotificationDestinationErrorView(
                    title: "CLP Structure Unavailable",
                    message: errorMessage ?? "This CLP structure version could not be loaded.",
                    retry: { Task { await load() } }
                )
            }
        }
        .task(id: "\(templateID):\(account.id):\(role.rawValue)") { await load() }
    }

    private func structureBody(_ template: JourneyTemplate) -> some View {
        let headerTitle = [programmeName, cohortLabel].compactMap { $0 }.joined(separator: " · ")
        let summaryText = role == .student
            ? (template.studentChangeSummary ?? template.changeSummary)
            : template.changeSummary

        return WorkspacePage(title: "CLP Structure v\(template.version)") {
            UfuqCard {
                Text(headerTitle.isEmpty ? template.cohortID : headerTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                Text("Version \(template.version)")
                    .font(.title3.bold())
                    .foregroundStyle(UfuqTheme.ink)
                if let publishedAt = template.publishedAt {
                    Text("Published \(publishedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
                if let start = template.semesterStartDate {
                    Text("Semester start: \(start.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption)
                        .foregroundStyle(UfuqTheme.secondaryText)
                }
                if let summaryText, !summaryText.isEmpty {
                    Divider()
                    Text(summaryText)
                        .font(.subheadline)
                        .foregroundStyle(UfuqTheme.ink)
                }
                Divider()
                Text(role == .coordinator
                     ? "Applies to new journeys in this cohort. Existing active journeys keep their assigned template version."
                     : "Applies to new journeys only. Existing active journeys keep their assigned template version.")
                    .font(.caption)
                    .foregroundStyle(UfuqTheme.secondaryText)
            }

            WorkspaceSection(title: "Stages (\(template.stages.count))") {
                ForEach(Array(template.stages.enumerated()), id: \.offset) { index, stage in
                    UfuqCard {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(index + 1). \(stage.structureTitle)")
                                .font(.headline)
                                .foregroundStyle(UfuqTheme.ink)
                            Spacer(minLength: 8)
                            Text(stage.structureScheduleLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UfuqTheme.action)
                        }
                        if let dueDate = stage.dueDate {
                            Text("Due \(dueDate.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                        if !stage.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(stage.instructions)
                                .font(.subheadline)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                        if !stage.requiredEvidence.isEmpty {
                            Text("Required evidence: \(stage.requiredEvidence.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(UfuqTheme.secondaryText)
                        }
                    }
                }
            }
        }
        .refreshable { await load() }
    }

    @MainActor
    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        guard FirebaseBootstrap.status == .ready else {
            errorMessage = "Firebase is not configured."
            return
        }
        do {
            let db = Firestore.firestore()
            let doc = try await db.collection("journeyTemplates").document(templateID).getDocument(source: .server)
            guard let data = doc.data() else {
                errorMessage = "This CLP structure version could not be found."
                return
            }
            let decoded = try FirebaseProjectService.decodeStructure(JourneyTemplate.self, data: data)
            guard decoded.id == doc.documentID, decoded.publishedAt != nil else {
                throw FirebaseProjectService.ReadError.invalidRecord
            }
            guard !Task.isCancelled else { return }
            template = decoded

            if let cohortDoc = try? await db.collection("cohorts").document(decoded.cohortID).getDocument(source: .server),
               let cohortData = cohortDoc.data() {
                let name = (cohortData["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let year = (cohortData["academicYear"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let label = [name.isEmpty ? decoded.cohortID : name, year.isEmpty ? nil : year]
                    .compactMap { $0 }.joined(separator: " · ")
                guard !Task.isCancelled else { return }
                cohortLabel = label
                if let programmeID = cohortData["programmeID"] as? String, !programmeID.isEmpty,
                   let programmeDoc = try? await db.collection("programmes").document(programmeID).getDocument(source: .server),
                   let programme = (programmeDoc.data()?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !programme.isEmpty {
                    guard !Task.isCancelled else { return }
                    programmeName = programme
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct NotificationDestinationErrorView: View {
    let title: String
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Retry", action: retry)
                .frame(minHeight: 44)
        }
    }
}
