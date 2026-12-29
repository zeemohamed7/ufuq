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

                ProfileRoleSwitcher(account: account)
                    .padding(.top, UfuqTheme.contentSpacing)
                ProfileSettingsGroup()
                    .padding(.top, UfuqTheme.contentSpacing)
            }
            if let error = authentication.errorMessage {
                ProfileErrorCard(message: error)
            }
        }
        .task { await loadCounts() }
        .navigationDestination(isPresented: $showingReviews) {
            ReviewsView(isDemo: false)
        }
        .navigationDestination(isPresented: $showingEditProfile) {
            if let account = authentication.account {
                SupervisorEditProfileView(account: account)
            }
        }
    }

    /// Quiet background load: if it fails, the rows simply show no number.
    private func loadCounts() async {
        guard let account = authentication.account, authentication.role == .supervisor,
              let snapshot = try? await SupervisorDashboardService().fetchSnapshot(uid: account.id) else { return }
        studentCount = snapshot.assignedStudentCount
        pendingReviews = snapshot.pendingReviewCount
    }
}
