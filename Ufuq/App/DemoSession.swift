import SwiftUI
import UfuqModels

@Observable
final class DemoSession {
    var applications = DemoApplications()
    var role: UserRole? {
        didSet {
            if role != oldValue {
                applications = DemoApplications()
                savedOpportunityIDs = []
            }
        }
    }
    var savedOpportunityIDs: Set<String> = []

    func signOut() {
        role = nil
        savedOpportunityIDs = []
    }
}

extension UserRole {
    var title: String {
        switch self {
        case .student: "Student"
        case .supervisor: "Academic supervisor"
        case .industryPartner: "Industry partner"
        case .coordinator: "Coordinator"
        }
    }
}

struct DemoWelcomeView: View {
    #if DEBUG
    @State private var showingFirebaseCheck = false
    #endif
    @Environment(DemoSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    private let roles: [UserRole] = [.student, .supervisor, .industryPartner, .coordinator]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UfuqTheme.spacing) {
                    Image("UfuqLogo").resizable().scaledToFit().frame(width: 120, height: 80).accessibilityHidden(true)
                    Text("UFUQ / أفق").font(.largeTitle.bold())
                    Text("Choose a demo role").font(.title2.bold())
                    Text("Preview the workspace for each role.")
                        .foregroundStyle(.secondary)
                    UfuqCard {
                        Label("Prototype demo", systemImage: "play.circle").font(.headline)
                        Text("Explore with sample data. No account is required and changes are not saved after closing the app.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        ForEach(roles, id: \.self) { role in
                            Button { session.role = role; dismiss() } label: {
                                HStack {
                                    Text("Explore as \(role.title.lowercased())")
                                    Spacer()
                                    Image(systemName: "arrow.right")
                                }.frame(minHeight: 44).padding(.vertical, UfuqTheme.compactSpacing).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    #if DEBUG
                    Button("Test Firebase connection") { showingFirebaseCheck = true }
                        .buttonStyle(.bordered)
                    #endif
                }.padding(UfuqTheme.spacing).foregroundStyle(UfuqTheme.ink)
            }.background(UfuqTheme.background)
            #if DEBUG
            .sheet(isPresented: $showingFirebaseCheck) { FirebaseCheckView() }
            #endif
        }
    }
}
