import SwiftUI

struct ApplicationsView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account, authentication.role == .student {
            LiveStudentView(account: account, explore: false).id(account.id)
        } else if let account = authentication.account, authentication.role == .industryPartner {
            PublisherApplicationsView(account: account).id(account.id)
        } else {
            FeaturePlaceholder(title: "Applications", symbol: "doc.text",
                message: "Application review is not available yet.")
        }
    }
}
