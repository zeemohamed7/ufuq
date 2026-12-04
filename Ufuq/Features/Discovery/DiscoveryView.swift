import SwiftUI

struct DiscoveryView: View {
    @Environment(AuthenticatedSession.self) private var authentication

    var body: some View {
        if let account = authentication.account {
            LiveStudentView(account: account, explore: true).id(account.id)
        }
    }
}
