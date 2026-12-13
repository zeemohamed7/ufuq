import SwiftUI

struct CVChecklistView: View {
    let viewModel: ProfileViewModel

    private var maximumMiB: Int { CVFile.maximumByteCount / (1024 * 1024) }

    var body: some View {
        WorkspacePage(title: "CV preparation") {
            WorkspaceSection(title: "What the app accepts") {
                UfuqCard {
                    point("PDF format only", symbol: "checkmark.circle")
                    point("Up to \(maximumMiB) MiB", symbol: "checkmark.circle")
                    point("The file must open as a readable PDF", symbol: "checkmark.circle")
                    point("File name of 255 characters or fewer", symbol: "checkmark.circle")
                }
            }
            WorkspaceSection(title: "Before you upload") {
                UfuqCard {
                    point("Keep it to one or two pages")
                    point("Put your name and contact email at the top")
                    point("List projects and skills that match the opportunities you want")
                    point("Check spelling and dates")
                    point("Leave out private details such as your home address or ID numbers")
                }
            }
            Text("Your CV is stored as a link-accessible PDF. Anyone who has the link can open it.")
                .font(.footnote).foregroundStyle(.secondary)
            NavigationLink {
                CVDocumentView(viewModel: viewModel)
            } label: {
                Text(viewModel.profile?.cv == nil ? "Upload your CV" : "Manage your CV")
            }
            .buttonStyle(WorkspaceActionStyle(primary: true))
        }
    }

    private func point(_ text: String, symbol: String = "circle") -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}
