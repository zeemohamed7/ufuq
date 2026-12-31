import PDFKit
import FirebaseFirestore
import SwiftUI
import UfuqModels

struct PartnerProjectApprovalsView: View {
    let project: Project
    @State private var currentProject: Project?
    @State private var items: [PartnerProjectApprovalService.Item] = []
    @State private var names: [String: String] = [:]
    @State private var loading = true
    @State private var error: String?

    private var liveProject: Project { currentProject ?? project }

    var body: some View {
        WorkspacePage(title: "Partner approvals") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(liveProject.title).font(.title2.bold())
                Spacer(minLength: 0)
                Label(
                    liveProject.status.rawValue.capitalized,
                    systemImage: liveProject.status == .active ? "circle.fill"
                        : liveProject.status == .completed ? "checkmark.circle.fill" : "xmark.circle"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(liveProject.status == .active ? UfuqTheme.success : UfuqTheme.action)
            }
            Text(
                liveProject.status == .completed
                    ? "This project is completed and closed. Historical partner approvals remain available below."
                    : "Approve each student’s proposal and sign off their final delivery."
            )
            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            if loading {
                ForEach(0..<2, id: \.self) { _ in
                    UfuqGlassCard {
                        Text("Student name").font(.headline)
                        Label("Partner approval", systemImage: "doc.text")
                        Text("Submission status").font(.subheadline)
                        Text("Open review").font(.subheadline.weight(.semibold))
                    }
                    .redacted(reason: .placeholder).disabled(true).accessibilityHidden(true)
                }
            } else if let error {
                ContentUnavailableView("Unable to load approvals", systemImage: "exclamationmark.triangle", description: Text(error))
                Button("Try again") { Task { await load() } }.buttonStyle(WorkspaceActionStyle())
            } else if items.isEmpty {
                ContentUnavailableView("No stages assigned", systemImage: "doc.badge.clock",
                                       description: Text("Proposal and final delivery stages will appear here once assigned."))
            } else {
                ForEach(items) { item in
                    NavigationLink {
                        PartnerProjectReviewView(item: item, studentName: names[item.milestone.studentID] ?? "Name unavailable")
                    } label: {
                        UfuqGlassCard {
                            Text(names[item.milestone.studentID] ?? "Name unavailable").font(.headline)
                            Label(item.title, systemImage: item.kind == .proposalApproval ? "doc.text" : "checkmark.seal")
                                .foregroundStyle(UfuqTheme.action)
                            Text(status(item)).font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                            HStack { Text("Open review"); Spacer(); Image(systemName: "chevron.right") }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(UfuqTheme.action)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func status(_ item: PartnerProjectApprovalService.Item) -> String {
        if item.decision != nil { return item.kind == .proposalApproval ? "Approved by partner" : "Signed off by partner" }
        if item.submission == nil { return "Awaiting student submission" }
        if item.ready { return "Ready for your review" }
        return "Awaiting proposal approval and academic Demo approval"
    }

    @MainActor private func load() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let current = try await FirebaseProjectMessagingService().project(id: project.id)
            let roster = await DiscussionMember.roster(current, ids: current.studentIDs)
            let result = try await PartnerProjectApprovalService.items(projectID: current.id)
            try Task.checkCancellation()
            currentProject = current
            names = Dictionary(roster.map { ($0.id, $0.name == $0.role ? "Name unavailable" : $0.name) }, uniquingKeysWith: { first, _ in first })
            items = result
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

struct PartnerProjectReviewView: View {
    let item: PartnerProjectApprovalService.Item
    let studentName: String
    @State private var pdf: PDFDocument?
    @State private var loading = true
    @State private var feedback = ""
    @State private var decision: PartnerProjectDecision?
    @State private var error: String?
    @State private var saving = false
    @State private var confirming = false

    var body: some View {
        WorkspacePage(title: item.title) {
            UfuqGlassCard {
                Text(studentName).font(.title2.bold())
                Text(item.milestone.stage == .launch ? "Project proposal" : "Demo & viva voce").font(.headline)
                if let submission = item.submission {
                    Text("Revision \(submission.version)").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
            if loading {
                UfuqPageLoadingView("Loading submission…")
            } else if let decision {
                PartnerDecisionSummary(decision: decision)
            }
            if let submission = item.submission, submission.fieldResponses != nil {
                UfuqGlassCard { ReflectionResponses(submission: submission) }
            }
            if let pdf {
                UfuqGlassCard {
                    ExpandablePDFPreview(document: pdf,
                        fileName: item.submission?.evidence.first?.fileName ?? "Submitted PDF")
                }
            }
            if !loading && decision == nil {
                if item.submission == nil {
                    Text("Waiting for the student to submit this stage.").foregroundStyle(UfuqTheme.secondaryText)
                } else if !item.ready {
                    Label("Final sign-off requires partner approval of the current proposal and academic approval of Demo & viva voce.", systemImage: "lock")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                } else {
                    UfuqGlassCard {
                        Text("Partner note (optional)").font(.headline)
                        TextField("Add a note", text: $feedback, prompt: Text("Add a note").foregroundStyle(UfuqTheme.secondaryText), axis: .vertical)
                            .lineLimit(3...8).disabled(saving)
                        Text("\(feedback.count)/2,000 characters").font(.caption).foregroundStyle(UfuqTheme.secondaryText)
                    }
                    Button(item.kind == .proposalApproval ? "Approve proposal" : "Confirm final sign-off") { confirming = true }
                        .buttonStyle(UfuqPrimaryButtonStyle())
                        .disabled(saving || (item.submission?.evidence.isEmpty == false && pdf == nil) || feedback.count > 2000)
                    if saving { UfuqLoadingView("Recording decision…") }
                }
            }
            if let error {
                Text(error).foregroundStyle(UfuqTheme.destructive)
                Button("Reload") { Task { await load() } }.disabled(saving)
            }
        }
        .task { await load() }
        .alert(item.kind == .proposalApproval ? "Approve this proposal?" : "Sign off this delivery?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) { }
            Button("Confirm") { Task { await save() } }
        } message: {
            Text("Your decision will be recorded for this student and revision. It cannot be edited and does not change academic approval.")
        }
        .navigationBarBackButtonHidden(saving)
    }

    @MainActor private func load() async {
        loading = true; error = nil; pdf = nil
        defer { loading = false }
        guard let submission = item.submission else { return }
        do {
            decision = try await PartnerProjectApprovalService.decision(submissionID: submission.id)
            guard !submission.evidence.isEmpty else { return }
            let data = try await LaunchProposalService.pdf(submission)
            try Task.checkCancellation()
            guard let document = PDFDocument(data: data), document.pageCount > 0 else {
                throw LaunchProposalService.Failure("The submitted PDF could not be opened.")
            }
            pdf = document
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    @MainActor private func save() async {
        guard !saving, let submission = item.submission else { return }
        saving = true; error = nil
        defer { saving = false }
        do {
            try await PartnerProjectApprovalService.approve(item, feedback: feedback)
            decision = try await PartnerProjectApprovalService.decision(submissionID: submission.id)
            guard decision != nil else { throw LaunchProposalService.Failure("Could not confirm the decision. Reload to check before retrying.") }
        } catch { self.error = error.localizedDescription }
    }
}

private struct PartnerDecisionSummary: View {
    let decision: PartnerProjectDecision
    var body: some View {
        UfuqGlassCard {
            Label(decision.kind == .proposalApproval ? "Proposal approved by partner" : "Final delivery signed off by partner", systemImage: "checkmark.seal")
                .font(.headline).foregroundStyle(UfuqTheme.success)
            Text(decision.partnerName).font(.subheadline.weight(.semibold))
            Text(decision.createdAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            if !decision.feedback.isEmpty { Text(decision.feedback).font(.subheadline) }
        }
    }
}

struct PartnerDecisionReceipt: View {
    let submissionID: String
    let kind: PartnerDecisionKind
    @State private var decision: PartnerProjectDecision?
    @State private var loading = true
    @State private var failed = false
    var body: some View {
        Group {
            if loading { UfuqLoadingView("Loading partner decision…") }
            else if let decision { PartnerDecisionSummary(decision: decision) }
            else {
                Label(failed ? "Partner decision unavailable" : kind == .proposalApproval ? "Awaiting partner proposal approval" : "Awaiting partner final sign-off", systemImage: "building.2")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
            }
        }.task(id: submissionID) {
            loading = true; failed = false
            defer { loading = false }
            do { decision = try await PartnerProjectApprovalService.decision(submissionID: submissionID) }
            catch { if !Task.isCancelled { failed = true } }
        }
    }
}


/// Resolves the current revision so supervisor views never display an older approval as current.
struct PartnerMilestoneDecisionStatus: View {
    let milestoneID: String
    @State private var submissionID: String?
    @State private var kind: PartnerDecisionKind?
    @State private var loading = true
    @State private var failed = false
    @State private var reloadID = UUID()

    var body: some View {
        Group {
            if loading {
                UfuqLoadingView("Checking partner decision…")
            } else if failed {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Partner decision unavailable").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    Button("Try again") { reloadID = UUID() }
                }
            } else if let kind {
                if let submissionID {
                    PartnerDecisionReceipt(submissionID: submissionID, kind: kind)
                        .id(submissionID)
                } else {
                    Label(kind == .proposalApproval ? "Partner proposal approval · No submission yet" : "Partner final sign-off · No submission yet",
                          systemImage: "building.2")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
        .task(id: "\(milestoneID)/\(reloadID)") {
            loading = true; failed = false; submissionID = nil; kind = nil
            defer { loading = false }
            do {
                let document = try await Firestore.firestore().collection("milestones")
                    .document(milestoneID).getDocument(source: .server)
                try Task.checkCancellation()
                switch document.get("stage") as? String {
                case "launch": kind = .proposalApproval
                case "landing": kind = .finalSignOff
                default: return
                }
                submissionID = document.get("currentSubmissionID") as? String
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}
