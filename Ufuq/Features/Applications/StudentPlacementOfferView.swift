import FirebaseFirestore
import SwiftUI
import UfuqModels

struct StudentPlacementOfferView: View {
    let store: LiveApplications
    let application: Application
    let offer: PlacementOffer
    @State private var destination: Project?
    @State private var pending: ApplicationStatus?
    @State private var responding: ApplicationStatus?
    @State private var feedback: Feedback?
    @State private var acceptedProject: Project?
    @State private var showingAcceptance = false

    private struct Feedback: Identifiable {
        let title: String
        let message: String
        var id: String { title }
    }

    private var opportunity: Opportunity? {
        store.opportunities.first { $0.id == application.opportunityID }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let outcome = PlacementOfferOutcome.resolve(application, at: context.date)
            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                PlacementOfferPassport(store: store, application: application, offer: offer, opportunity: opportunity,
                                       outcome: outcome)
                if let outcome, outcome.explanation != nil {
                    StudentOfferOutcomeNotice(outcome: outcome, canExplore: store.placementRestriction == nil)
                }
                if let description = opportunity?.description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    UfuqGlassCard {
                        Text("Role Overview").font(.headline).accessibilityAddTraits(.isHeader)
                        Text(description).font(.subheadline).lineSpacing(3)
                    }
                }
                if application.status == .accepted {
                    AcceptedOfferWorkspace(application: application)
                }
                if outcome == .awaitingResponse && acceptedProject == nil {
                    if let reason = store.placementRestriction {
                        Label(reason, systemImage: "info.circle").font(.subheadline)
                    } else if store.applications.contains(where: { $0.id != application.id && $0.status == .accepted }) {
                        Text("You’ve already accepted a placement offer.")
                            .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                    } else {
                        Button(responding == .accepted ? "Accepting…" : "Accept offer") { pending = .accepted }
                            .buttonStyle(WorkspaceActionStyle(primary: true))
                            .disabled(responding != nil)
                    }
                    Button(responding == .declined ? "Declining…" : "Decline offer", role: .destructive) {
                        pending = .declined
                    }
                    .buttonStyle(UfuqDestructiveButtonStyle())
                    .disabled(responding != nil)
                }
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { destination != nil }, set: { if !$0 { destination = nil } }
        )) {
            if let destination {
                PlacementOnboardingView.PlacementJourneyEntryView(project: destination)
            }
        }
        .sheet(isPresented: $showingAcceptance) {
            OfferAcceptanceCelebration(title: opportunity?.title ?? "Your placement") {
                showingAcceptance = false
                destination = acceptedProject
            }
            .presentationDragIndicator(.visible)
        }
        .alert(pending == .accepted ? "Accept this offer?" : "Decline this offer?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        )) {
            if let pending {
                Button(pending == .accepted ? "Accept offer" : "Decline offer",
                       role: pending == .declined ? .destructive : nil) {
                    respond(pending)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(item: $feedback) { feedback in
            Alert(title: Text(feedback.title), message: Text(feedback.message), dismissButton: .default(Text("OK")))
        }
    }

    private func respond(_ response: ApplicationStatus) {
        guard responding == nil else { return }
        responding = response
        Task {
            defer { responding = nil }
            do {
                let project = try await store.respond(to: application, accept: response == .accepted)
                if response == .accepted {
                    acceptedProject = project
                    showingAcceptance = true
                }
                if response == .declined {
                    feedback = Feedback(title: "Offer declined", message: "You can find this application in History.")
                }
            } catch {
                let failure = error as NSError
                let message = failure.domain == FirestoreErrorDomain &&
                    failure.code == FirestoreErrorCode.permissionDenied.rawValue
                    ? "Your response couldn’t be saved. Refresh the offer and try again. If this continues, ask your coordinator to check your placement access."
                    : error.localizedDescription
                feedback = Feedback(title: "Unable to respond", message: message)
            }
        }
    }
}

private struct PlacementOfferPassport: View {
    let store: LiveApplications
    let application: Application
    let offer: PlacementOffer
    let opportunity: Opportunity?
    let outcome: PlacementOfferOutcome?
    @State private var headerHeight: CGFloat = 0

    private let inset: CGFloat = UfuqTheme.spacing
    private var seamY: CGFloat { inset + headerHeight + UfuqTheme.contentSpacing + 0.5 }

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            header
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }

            PassportPerforation()
                .stroke(UfuqTheme.action.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
                .frame(height: 1)
                .padding(.horizontal, -inset)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Offer Terms").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(offer.terms).lineSpacing(3).textSelection(.enabled)
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    Capsule().fill(UfuqTheme.action).frame(width: 3).accessibilityHidden(true)
                }

                if let opportunity {
                    Divider()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { locationPills(opportunity) }
                            .fixedSize(horizontal: true, vertical: true)
                        VStack(alignment: .leading, spacing: 8) { locationPills(opportunity) }
                    }
                    dates(opportunity)
                }
                if outcome == .awaitingResponse {
                    Label("Respond by \(offer.responseDeadline.formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                        .font(.footnote).foregroundStyle(UfuqTheme.secondaryText)
                }
            }
        }
        .padding(inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ufuqGlass(radius: 28, tint: UfuqTheme.accent.opacity(0.12))
        .mask { PassportOutline(seamY: seamY).fill(style: FillStyle(eoFill: true)) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            HStack(alignment: .center, spacing: UfuqTheme.compactSpacing) {
                if let organization = opportunity?.organizationName, !organization.isEmpty {
                    Label(organization, systemImage: "building.2")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                NavigationLink {
                    ApplicationStatusView(store: store, applicationID: application.id, showsOffer: false)
                } label: {
                    Image(systemName: "doc.text")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(UfuqTheme.action)
                        .frame(width: 44, height: 44)
                        .glassControl(radius: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View application")
            }
            Text(opportunity?.title ?? "Placement offer")
                .font(.title.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if application.status == .accepted {
                acceptedStamp
            } else {
                status
            }
        }
        .background(alignment: .bottomTrailing) {
            JourneyPlanetArtwork(asset: "JourneyOrbit", showsOrbit: true)
                .frame(width: 100, height: 100)
                .opacity(0.13)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var status: some View {
        Label(outcome?.title ?? application.status.applicationTitle,
              systemImage: outcome?.symbol ?? "envelope")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(outcome == .awaitingResponse ? UfuqTheme.action : UfuqTheme.secondaryText)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(UfuqTheme.secondaryText.opacity(0.08), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }

    private var acceptedStamp: some View {
        OfferAcceptedStamp()
            .rotationEffect(.degrees(-8))
            .padding(4)
            .accessibilityLabel("Offer accepted")
    }

    @ViewBuilder
    private func locationPills(_ opportunity: Opportunity) -> some View {
        pill(opportunity.arrangement.rawValue.capitalized, symbol: "location")
        if !opportunity.location.isEmpty { pill(opportunity.location, symbol: "mappin") }
    }

    private func pill(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(UfuqTheme.action.opacity(0.1), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func dates(_ opportunity: Opportunity) -> some View {
        if let start = opportunity.startDate, let end = opportunity.endDate {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    dateEndpoint("Starts", date: start)
                    ZStack {
                        PassportPerforation().stroke(UfuqTheme.action.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                            .frame(height: 1)
                        Image(systemName: "paperplane.fill").foregroundStyle(UfuqTheme.action)
                            .font(.caption).padding(4)
                    }
                    .frame(minWidth: 30)
                    dateEndpoint("Ends", date: end)
                }
                .fixedSize(horizontal: true, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    dateEndpoint("Starts", date: start)
                    dateEndpoint("Ends", date: end)
                }
            }
        } else if let start = opportunity.startDate {
            dateEndpoint("Starts", date: start)
        } else if let end = opportunity.endDate {
            dateEndpoint("Ends", date: end)
        }
    }

    private func dateEndpoint(_ title: String, date: Date) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(UfuqTheme.secondaryText)
            Label(date.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                .font(.subheadline.weight(.medium))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct PassportPerforation: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct PassportOutline: Shape {
    let seamY: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 28)
        for x in [rect.minX, rect.maxX] {
            path.addEllipse(in: CGRect(x: x - 10, y: seamY - 10, width: 20, height: 20))
        }
        return path
    }
}

private struct AcceptedOfferWorkspace: View {
    let application: Application
    @State private var project: Project?
    @State private var failed = false
    @State private var loading = true
    var body: some View {
        Group {
            if let project {
                NavigationLink {
                    PlacementOnboardingView.PlacementJourneyEntryView(project: project)
                } label: {
                    Label("Open placement", systemImage: "arrow.right")
                }
                .buttonStyle(WorkspaceActionStyle(primary: true))
            } else if loading {
                UfuqLoadingView("Checking placement…")
            } else if failed {
                Button("Retry loading placement") { Task { await load() } }
            }
        }
        .task(id: application.id) { await load() }
    }

    private func load() async {
        loading = true
        failed = false
        defer { loading = false }
        do { project = try await assignedProject() }
        catch { failed = true }
    }

    private func assignedProject() async throws -> Project? {
        let db = Firestore.firestore()
        let link = try await db.collection("projectMemberships").document(application.id).getDocument(source: .server)
        guard link.exists else { return nil }
        let membership = try link.data(as: ProjectMembership.self)
        guard membership.applicationID == application.id, membership.studentID == application.studentID else { return nil }
        let assigned = try await db.collection("projects").document(membership.projectID)
            .getDocument(source: .server).data(as: Project.self)
        guard assigned.id == membership.projectID, assigned.opportunityID == application.opportunityID,
              assigned.studentIDs.contains(application.studentID), assigned.status == .active else { return nil }
        return assigned
    }
}


private struct OfferAcceptedStamp: View {
    var body: some View {
        Label("ACCEPTED", systemImage: "checkmark.seal.fill")
            .font(.headline.weight(.heavy))
            .tracking(2)
            .foregroundStyle(UfuqTheme.success)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(UfuqTheme.success.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(UfuqTheme.success, lineWidth: 2)
                    .padding(3)
            }
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(UfuqTheme.success, lineWidth: 1))
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct OfferAcceptanceCelebration: View {
    let title: String
    let onContinue: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stamped = false
    @State private var burst = false
    @State private var contentHeight: CGFloat = 420

    var body: some View {
        ScrollView {
            VStack(spacing: UfuqTheme.spacing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(UfuqTheme.action.opacity(0.08))
                    Image(systemName: "globe.europe.africa")
                        .font(.system(size: 100, weight: .ultraLight))
                        .foregroundStyle(UfuqTheme.action.opacity(0.16))
                    OfferAcceptedStamp()
                        .rotationEffect(.degrees(stamped ? -10 : -24))
                        .scaleEffect(stamped ? 1 : 1.65)
                        .opacity(stamped ? 1 : 0)
                    if !reduceMotion {
                        Image("LaunchReadyRocket").resizable().scaledToFit()
                            .frame(width: 30, height: 50)
                            .offset(x: 97, y: burst ? -72 : 54)
                            .opacity(burst ? 0 : 1)
                            .animation(.easeIn(duration: 0.85), value: burst)
                        ForEach(0..<10) { index in
                            let angle = Double(index) * .pi / 5
                            Image(systemName: index.isMultiple(of: 2) ? "sparkle" : "star.fill")
                                .font(.caption)
                                .foregroundStyle(index.isMultiple(of: 2) ? UfuqTheme.action : UfuqTheme.gold)
                                .offset(x: cos(angle) * (burst ? 130 : 45),
                                        y: sin(angle) * (burst ? 75 : 25))
                                .opacity(burst ? 0 : stamped ? 1 : 0)
                        }
                    }
                }
                .frame(height: 155)
                .accessibilityHidden(true)
                Text("You’re going places!").font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("You’ve accepted your offer for \(title).")
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                Button("Open placement", action: onContinue)
                    .buttonStyle(UfuqPrimaryButtonStyle())
            }
            .multilineTextAlignment(.center)
            .padding(UfuqTheme.spacing)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height in
                if height > 0 { contentHeight = height }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight + 20)])
        .background { WorkspaceBackground() }
        .foregroundStyle(UfuqTheme.ink)
        .sensoryFeedback(.success, trigger: stamped)
        .task {
            guard !stamped else { return }
            if reduceMotion {
                stamped = true
            } else {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.58)) { stamped = true }
                do { try await Task.sleep(for: .milliseconds(240)) } catch { return }
                withAnimation(.easeOut(duration: 0.65)) { burst = true }
            }
        }
    }
}
