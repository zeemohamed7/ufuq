import SwiftUI
import UfuqModels

extension ApplicantBand {
    var tint: Color {
        switch self {
        case .strong: .green
        case .good: UfuqTheme.action
        case .partial: .orange
        case .limited: .secondary
        }
    }
}

/// Small label showing how well an applicant covers the listing. It never says anything
/// about the person: a missing CV shows profile fit only.
struct ApplicantMatchBadge: View {
    let score: ApplicantScore
    var analysing = false

    var body: some View {
        HStack(spacing: 6) {
            if let band = score.band, let overall = score.overall {
                pill("\(band.title) match · \(overall)%", tint: band.tint, symbol: "sparkles")
            } else if let fit = score.profileFit {
                pill("Profile fit \(fit)%", tint: .secondary, symbol: "person.crop.circle")
            }
            if analysing, score.overall == nil, score.cv == .notAssessed(.pending) {
                ProgressView().controlSize(.mini)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func pill(_ text: String, tint: Color, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tint.opacity(0.14), in: Capsule())
    }
}
