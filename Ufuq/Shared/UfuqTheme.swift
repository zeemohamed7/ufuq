import SwiftUI

// Semantic tokens shared by every feature. Values follow the design document.
enum UfuqTheme {
    static let background = adaptive(light: 0xF5F3EF, dark: 0x060914)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x10182B)
    static let ink = adaptive(light: 0x172442, dark: 0xF1F4FF)
    static let accent = adaptive(light: 0xB69CFF, dark: 0x8B5CF6)
    static let gold = Color(red: 243/255, green: 201/255, blue: 105/255)
    static let spacing: CGFloat = 20
    static let radius: CGFloat = 24

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255)/255,
                           green: CGFloat((hex >> 8) & 255)/255,
                           blue: CGFloat(hex & 255)/255, alpha: 1)
        })
    }
}

struct UfuqCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(UfuqTheme.spacing)
            .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
            .foregroundStyle(UfuqTheme.ink)
    }
}

struct FeaturePlaceholder: View {
    let title: String
    let symbol: String
    let message: String
    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .background(UfuqTheme.background)
            .navigationTitle(title)
    }
}
