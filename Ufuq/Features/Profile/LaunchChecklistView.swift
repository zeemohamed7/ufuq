import SwiftUI
import UfuqModels

struct LaunchChecklistView: View {
    let viewModel: ProfileViewModel
    @AppStorage private var cvReviewed: Bool
    @AppStorage private var reviewedDocument: String
    @State private var consentError: String?
    @AppStorage private var celebratedReadiness: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launching = false
    @State private var rocketLaunched = false

    init(viewModel: ProfileViewModel) {
        self.viewModel = viewModel
        _celebratedReadiness = AppStorage(wrappedValue: false, "launchReadinessCelebrated.\(viewModel.account.id)")
        _cvReviewed = AppStorage(wrappedValue: false, "cvReviewed.\(viewModel.account.id)")
        _reviewedDocument = AppStorage(wrappedValue: "", "cvPreparationDocument.\(viewModel.account.id)")
    }
    
    private var checklist: LaunchChecklist? {
        guard let profile = viewModel.profile else { return nil }
        let documentKey = profile.cv.map { "\($0.id)|\($0.storagePath)" } ?? ""
        return LaunchChecklist(profile: profile, cvReviewed: cvReviewed && reviewedDocument == documentKey)
    }

    var body: some View {
        WorkspacePage(title: "Launch checklist") {
            if viewModel.profile == nil {
                UfuqGlassCard {
                    Label("Profile not set up yet", systemImage: "person.crop.circle.badge.questionmark")
                        .font(.headline)
                    Text("Your student profile has not been created yet.")
                        .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                }
            } else {
                summaryCard
                stepsList
                consentCard
            }
        }
        .task(id: "\(checklist?.readyCount ?? -1)/\(reduceMotion)") {
            await celebrateReadiness()
        }
    }

    private var summaryCard: some View {
        let ready = checklist?.readyCount ?? 0
        let total = checklist?.steps.count ?? 4
        return VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: UfuqTheme.spacing) {
                    readinessRing(ready: ready, total: total)
                    Divider().frame(height: 84)
                    readinessTitle(ready: ready, total: total)
                }
                VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
                    readinessRing(ready: ready, total: total)
                    readinessTitle(ready: ready, total: total)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            GeometryReader { geometry in
                Ellipse()
                    .stroke(LinearGradient(colors: [.clear, UfuqTheme.action, UfuqTheme.gold, .clear],
                                           startPoint: .leading, endPoint: .trailing), lineWidth: 2)
                    .frame(width: geometry.size.width * 1.3, height: 100)
                    .shadow(color: UfuqTheme.action.opacity(0.6), radius: 12)
                    .position(x: geometry.size.width / 2, y: 108)
            }
            .frame(height: 72)
            .clipped()
            .accessibilityHidden(true)
        }
        .padding(.top, UfuqTheme.contentSpacing)
        .overlay(alignment: .bottomTrailing) {
            if checklist?.next == nil && (launching || reduceMotion) {
                Image("LaunchReadyRocket").resizable().scaledToFit()
                    .frame(width: 70, height: 104)
                    .rotationEffect(.degrees(rocketLaunched ? 12 : 0))
                    .offset(x: rocketLaunched ? 20 : -8, y: rocketLaunched ? -210 : 0)
                    .opacity(rocketLaunched ? 0 : 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func readinessRing(ready: Int, total: Int) -> some View {
        ZStack {
            Circle().stroke(UfuqTheme.action.opacity(0.15), lineWidth: 7)
            Circle().trim(from: 0, to: CGFloat(ready) / CGFloat(max(1, total)))
                .stroke(UfuqTheme.action, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: ready)
            Text("\(ready)/\(total)").font(.title3.bold()).monospacedDigit()
        }
        .frame(width: 92, height: 92)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ready) of \(total) readiness steps complete")
    }

    private func readinessTitle(ready: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ready to apply").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("\(ready) of \(total) complete").font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @MainActor
    private func celebrateReadiness() async {
        guard let checklist, checklist.next == nil, !celebratedReadiness else { return }
        guard !reduceMotion else {
            celebratedReadiness = true
            return
        }
        launching = true
        rocketLaunched = false
        defer {
            launching = false
            rocketLaunched = false
        }
        do {
            try await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeIn(duration: 1.2)) { rocketLaunched = true }
            try await Task.sleep(for: .milliseconds(1400))
            celebratedReadiness = true
        } catch {
            return
        }
    }

    private var stepsList: some View {
        VStack(spacing: 0) {
            if let checklist, let profile = viewModel.profile {
                ForEach(Array(checklist.steps.enumerated()), id: \.element.id) { index, step in
                    stepRow(step, isNext: checklist.next == step.kind,
                            isLast: index == checklist.steps.count - 1, profile: profile)
                }
            }
        }
    }

    private func stepRow(_ step: LaunchStep, isNext: Bool, isLast: Bool,
                         profile: StudentProfile) -> some View {
        HStack(alignment: .top, spacing: UfuqTheme.contentSpacing) {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(step.isReady ? UfuqTheme.action : UfuqTheme.background)
                    Circle().strokeBorder(
                        step.isReady || isNext ? UfuqTheme.action : UfuqTheme.border,
                        lineWidth: isNext ? 3 : 2
                    )
                    if step.isReady {
                        Image(systemName: "checkmark").font(.caption.weight(.bold))
                            .foregroundStyle(UfuqTheme.onAction)
                    }
                }
                .frame(width: 26, height: 26)
                if !isLast {
                    Rectangle()
                        .fill(step.isReady ? UfuqTheme.action.opacity(0.6) : UfuqTheme.border)
                        .frame(width: 2)
                }
            }
            .frame(width: 32)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text(stepTitle(step.kind)).font(.headline)
                Text(step.isReady ? "Ready" : stepDetail(step.kind, profile: profile))
                    .font(.subheadline).foregroundStyle(UfuqTheme.secondaryText)
                if step.kind == .cvReview, profile.cv != nil {
                    NavigationLink {
                        CVChecklistView(viewModel: viewModel)

                    } label: {
                        Label("Review CV", systemImage: "doc.text.magnifyingglass")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                            .padding(.horizontal, UfuqTheme.contentSpacing)
                    }
                    .buttonStyle(.plain)
                    .ufuqGlass(radius: UfuqTheme.controlRadius, interactive: true)
                } else if !step.isReady && step.kind != .cvReview {
                    NavigationLink {
                        if step.kind == .cv {
                            CVDocumentView(viewModel: viewModel)
                        } else {
                            EditProfileView(viewModel: viewModel)
                        }
                    } label: {
                        Label(step.kind == .cv ? "Upload CV" :
                              (step.kind == .skillsAndInterests && !profile.skills.isEmpty ? "Add interests" : "Complete profile"),
                              systemImage: step.kind == .cv ? "arrow.up.doc" : "pencil")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                            .padding(.horizontal, UfuqTheme.contentSpacing)
                    }
                    .buttonStyle(.plain)
                    .ufuqGlass(radius: UfuqTheme.controlRadius, tint: isNext ? UfuqTheme.action.opacity(0.15) : nil,
                               interactive: true)
                }
            }
            .padding(.top, 2)
            .padding(.bottom, isLast ? 0 : 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityValue(step.isReady ? "Ready" : isNext ? "Next step" : "To do")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func stepTitle(_ kind: LaunchStepKind) -> String {
        switch kind {
        case .profile: "Complete your profile"
        case .skillsAndInterests: "Add skills & interests"
        case .cv: "Upload your CV"
        case .cvReview: "Review CV readiness"
        }
    }

    private func stepDetail(_ kind: LaunchStepKind, profile: StudentProfile) -> String {
        switch kind {
        case .profile:
            return "\(viewModel.account.displayName) · \(profile.programme)"
        case .skillsAndInterests:
            let parts = profile.skills.map(\.displayName) + profile.interests
            if profile.skills.isEmpty { return "Choose your skills and interests." }
            if profile.interests.isEmpty { return "Add interests to complete this step." }
            return parts.prefix(3).joined(separator: " · ")
        case .cv:
            guard let cv = profile.cv else { return "Many opportunities require a CV." }
            let size = ByteCountFormatter.string(fromByteCount: Int64(cv.byteCount), countStyle: .file)
            return "\(cv.fileName) · PDF · \(size)"
        case .cvReview:
            return "Check structure and role-specific evidence"
        }
    }

    private var consentCard: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
            Toggle(isOn: Binding(
                get: { viewModel.profile?.recommendationConsent ?? false },
                set: { enabled in
                    consentError = nil
                    Task {
                        if !(await viewModel.setRecommendationConsent(enabled)) {
                            consentError = viewModel.saveError
                        }
                    }
                }
            )) {
                Label(viewModel.saving ? "Saving…" : "Opportunity recommendations", systemImage: "lock")
                    .font(.subheadline.weight(.medium))
            }
            .tint(UfuqTheme.action)
            .disabled(viewModel.saving || viewModel.profile == nil)
            .frame(minHeight: 44)
            if let consentError {
                Text(consentError).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
        }
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .padding(.vertical, 4)
        .ufuqGlass(radius: 16)
        .padding(.top, UfuqTheme.spacing)
    }
}
