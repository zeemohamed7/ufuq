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

/// "Why this match" card for the applicant detail screen. A score ring and two bars give the
/// picture at a glance, skill chips show what was and was not found, and the exact CV lines sit
/// behind a disclosure. It is decision support only.
struct ApplicantMatchExplanation: View {
    let score: ApplicantScore
    let analysing: Bool
    @State private var showEvidence = false

    private var headline: Int? { score.overall ?? score.profileFit }
    private var tint: Color { score.band?.tint ?? .secondary }

    var body: some View {
        UfuqGlassCard {
            VStack(alignment: .leading, spacing: 16) {
                header
                if score.listingClusterCount > 0 {
                    meter("Profile skills", detail: "\(score.matchedClusters.count) of \(score.listingClusterCount) areas",
                          fraction: Double(score.matchedClusters.count) / Double(score.listingClusterCount),
                          symbol: "person.crop.circle")
                }
                cvSection
                Text("Assistive only. Read the full profile and CV; the decision stays with you.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(tint.opacity(0.18), lineWidth: 7)
                Circle().trim(from: 0, to: Double(headline ?? 0) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(headline.map { "\($0)%" } ?? "–")
                    .font(.system(.headline, design: .rounded).weight(.bold))
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Label("Why this match", systemImage: "sparkles").font(.headline)
                if let band = score.band {
                    Text("\(band.title) match").font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                } else {
                    Text(analysing && score.cv == .notAssessed(.pending) ? "Reading CV…" : "Profile fit only")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var cvSection: some View {
        switch score.cv {
        case .assessed(let result):
            let total = result.verified.count + result.missing.count
            meter("CV evidence", detail: "\(result.verified.count) of \(total) skills",
                  fraction: total == 0 ? 0 : Double(result.verified.count) / Double(total),
                  symbol: "doc.text")
            if !result.verified.isEmpty {
                chipGroup("Found in CV", result.verified.map(\.requirement), found: true)
            }
            if !result.missing.isEmpty {
                chipGroup("Not found in CV text", result.missing, found: false)
            }
            if !result.verified.isEmpty {
                DisclosureGroup(isExpanded: $showEvidence) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(result.verified.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.requirement).font(.footnote.weight(.semibold))
                                Text("\u{201C}\(item.cvLine)\u{201D}").font(.footnote).foregroundStyle(.secondary)
                                if item.kind == .synonym {
                                    Text("Close equivalent, not the exact wording.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Text("A skill marked not found may still appear in the CV in other words.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                } label: {
                    Text(showEvidence ? "Hide CV lines" : "Show CV lines").font(.subheadline.weight(.semibold))
                }
                .tint(UfuqTheme.action)
            }
        case .notAssessed:
            Label(score.cvSummary, systemImage: "doc.questionmark")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func meter(_ title: String, detail: String, fraction: Double, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
                Spacer()
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.2))
                    Capsule().fill(UfuqTheme.action).frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }

    private func chipGroup(_ title: String, _ names: [String], found: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ChipFlowLayout(spacing: 6) {
                ForEach(names, id: \.self) { name in
                    Label(name, systemImage: found ? "checkmark" : "minus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(found ? Color.green : Color.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background((found ? Color.green : Color.secondary).opacity(0.14), in: Capsule())
                        .accessibilityLabel(found ? "\(name), found in CV" : ApplicantScore.missingLine(for: name))
                }
            }
        }
    }
}
