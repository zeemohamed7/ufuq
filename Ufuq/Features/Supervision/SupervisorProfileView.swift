//
//  SupervisorProfileView.swift
//  Ufuq
//
//  Created by Widad Mohamed on 05/12/2026.
//

import SwiftUI
import UfuqModels

struct SupervisorProfileView: View {
    var onSelectTab: (AppTab) -> Void = { _ in }

    @Environment(AuthenticatedSession.self) private var authentication
    @State private var showingReviews = false
    @State private var showingEditProfile = false
    @State private var countsUnavailable = false
    @State private var countAttempt = 0
    @State private var studentCount: Int?
    @State private var pendingReviews: Int?

    var body: some View {
        WorkspacePage(title: "Profile") {
            if let account = authentication.account {
                ProfileIdentityHeader(
                    account: account,
                    details: ["Academic Supervisor", account.email],
                    onEditProfile: { showingEditProfile = true }
                )
                ProfileAboutMe(introduction: account.introduction, onAdd: { showingEditProfile = true })

                ProfileMenuGroup {
                    Button { onSelectTab(.students) } label: {
                        ProfileMenuRow(title: "Assigned students", symbol: "person.2",
                                       value: studentCount.map(String.init))
                    }
                    .buttonStyle(.plain)
                    Divider()
                    Button { showingReviews = true } label: {
                        ProfileMenuRow(title: "Submission reviews", symbol: "list.clipboard",
                                       value: pendingReviews.map { "\($0) pending" })
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, UfuqTheme.contentSpacing)

                if countsUnavailable {
                    UfuqFeedback(kind: .warning, message: "Some profile counts are unavailable.") {
                        countAttempt += 1
                    }
                }
                ProfileRoleSwitcher(account: account)
                    .padding(.top, UfuqTheme.contentSpacing)
                ProfileSettingsGroup()
                    .padding(.top, UfuqTheme.contentSpacing)
            }
            if let error = authentication.errorMessage {
                ProfileErrorCard(message: error)
            }
        }
        .task(id: "\(authentication.account?.id ?? "")/\(countAttempt)") { await loadCounts() }
        .navigationDestination(isPresented: $showingReviews) {
            ReviewsView(isDemo: false)
        }
        .navigationDestination(isPresented: $showingEditProfile) {
            if let account = authentication.account {
                SupervisorEditProfileView(account: account)
            }
        }
    }

    private func loadCounts() async {
        studentCount = nil
        pendingReviews = nil
        countsUnavailable = false
        guard let account = authentication.account, authentication.role == .supervisor else { return }
        do {
            let snapshot = try await SupervisorDashboardService().fetchSnapshot(uid: account.id)
            guard !Task.isCancelled, authentication.account?.id == account.id else { return }
            studentCount = snapshot.roster?.count
            if snapshot.warnings.isEmpty && !snapshot.isLoadingDetails {
                pendingReviews = snapshot.pendingReviewCount
            }
            countsUnavailable = studentCount == nil || pendingReviews == nil
        } catch {
            if !Task.isCancelled { countsUnavailable = true }
        }
    }
}
