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
                VStack(alignment: .leading, spacing: 28) {
                    Image(systemName: "sparkles").font(.system(size: 48)).foregroundStyle(UfuqTheme.accent)
                    Text("UFUQ / أفق").font(.largeTitle.bold())
                    Text("Your next horizon.").font(.title2)
                    Text("Discover opportunities. Build experience. See how far you’ve come.")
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
                                }.padding(.vertical, 10).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    #if DEBUG
                    Button("Test Firebase connection") { showingFirebaseCheck = true }
                        .buttonStyle(.bordered)
                    #endif
                }.padding(24).foregroundStyle(UfuqTheme.ink)
            }.background(UfuqTheme.background)
            #if DEBUG
            .sheet(isPresented: $showingFirebaseCheck) { FirebaseCheckView() }
            #endif
        }
    }
}
