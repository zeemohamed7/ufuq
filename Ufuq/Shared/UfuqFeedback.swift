import SwiftUI

/// Inline feedback keeps the current content and any unsaved input accessible.
struct UfuqFeedback: View {
    enum Kind { case success, warning, error }
    let kind: Kind
    let message: String
    var retry: (() -> Void)? = nil

    private var symbol: String {
        switch kind {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.circle.fill"
        }
    }

    private var tint: Color {
        switch kind {
        case .success: .green
        case .warning: UfuqTheme.gold
        case .error: UfuqTheme.destructive
        }
    }

    var body: some View {
        HStack(spacing: UfuqTheme.compactSpacing) {
            Image(systemName: symbol).foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(message).font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let retry {
                Button("Retry", action: retry)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UfuqTheme.action)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
                    .accessibilityHint(message)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

private struct SubmissionSuccessKey: EnvironmentKey {
    static let defaultValue: @MainActor () -> Void = {}
}

private struct ShowSuccessKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { _ in }
}

extension EnvironmentValues {
    var showApplicationSubmitted: @MainActor () -> Void {
        get { self[SubmissionSuccessKey.self] }
        set { self[SubmissionSuccessKey.self] = newValue }
    }

    var showSuccess: @MainActor (String) -> Void {
        get { self[ShowSuccessKey.self] }
        set { self[ShowSuccessKey.self] = newValue }
    }
}

/// Owned above the navigation stacks so dismissing a successful form keeps its feedback visible.
struct UfuqSuccessHost: ViewModifier {
    let sessionKey: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var toast: Notice?

    private struct Notice: Identifiable {
        let id = UUID()
        let message: String
        let session: String
        var isSubmission = false
    }

    func body(content: Content) -> some View {
        content
            .environment(\.showSuccess) { message in
                toast = Notice(message: message, session: sessionKey)
            }
            .environment(\.showApplicationSubmitted) {
                toast = Notice(message: "Application submitted", session: sessionKey, isSubmission: true)
            }
            .overlay(alignment: .top) {
                if let toast, toast.session == sessionKey {
                    HStack(spacing: UfuqTheme.compactSpacing) {
                        if toast.isSubmission {
                            SubmittedPlane()
                        } else {
                            DrawnCheck()
                        }
                        Text(toast.message).foregroundStyle(UfuqTheme.ink)
                    }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .ufuqGlass(radius: 20)
                        .padding(.horizontal, UfuqTheme.spacing)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                        .id(toast.id)
                        .transition(.opacity)
                        .task(id: toast.id) {
                            AccessibilityNotification.Announcement(toast.message).post()
                            do { try await Task.sleep(for: .seconds(3)) } catch { return }
                            if self.toast?.id == toast.id { self.toast = nil }
                        }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: toast?.id)
            .onChange(of: sessionKey) { toast = nil }
    }

    private struct SubmittedPlane: View {
        @Environment(\.accessibilityReduceMotion) private var reduced
        @State private var flying = false
        var body: some View {
            Image(systemName: "paperplane.fill").foregroundStyle(UfuqTheme.action)
                .offset(x: flying || reduced ? 0 : -28, y: flying || reduced ? 0 : 24)
                .onAppear { withAnimation(reduced ? nil : .spring(duration: 0.55)) { flying = true } }
                .sensoryFeedback(.success, trigger: flying)
                .accessibilityHidden(true)
        }
    }
}
