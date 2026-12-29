import SwiftUI
import UfuqModels

/// Publishing accents use the existing Ufuq purple, gold and cyan palette.
enum OpportunityPalette {
    static let gold = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 243/255, green: 201/255, blue: 105/255, alpha: 1)
        : UIColor(red: 122/255, green: 74/255, blue: 5/255, alpha: 1) })
    static let cyan = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 117/255, green: 213/255, blue: 255/255, alpha: 1)
        : UIColor(red: 0, green: 97/255, blue: 122/255, alpha: 1) })

    static func status(_ status: OpportunityStatus) -> Color {
        switch status {
        case .draft: gold
        case .published: UfuqTheme.action
        case .closed: cyan
        }
    }
}

struct OpportunityCoverImage: View {
    let image: CloudinaryImage
    var height: CGFloat = 160

    var body: some View {
        UfuqRemoteImage(url: image.secureURL.scheme == "https" ? image.secureURL : nil) { phase in
            switch phase {
            case .success(let loaded):
                loaded.resizable().scaledToFill()
            case .failure:
                placeholder("Image couldn’t load", symbol: "photo.badge.exclamationmark")
            default:
                ZStack {
                    UfuqTheme.surface
                    UfuqLoadingView("Loading image…")
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .clipped().clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityLabel("Opportunity cover image")
    }

    private func placeholder(_ title: String, symbol: String) -> some View {
        ZStack {
            LinearGradient(colors: [UfuqTheme.action.opacity(0.16), OpportunityPalette.cyan.opacity(0.12)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(UfuqTheme.ink)
        }
    }
}
