import SwiftUI

struct CrewGreeting: View {
    let role: CrewRole?
    let greeting: String
    let count: Int?
    let prompt: String?
    var incomplete = false
    var concerned = false
    var celebrating = false

    var body: some View {
        HStack(spacing: 16) {
            if let role {
                UfuqCrew(role: role, concerned: concerned, celebrating: celebrating)
                    .scaleEffect(1.24)
                    .frame(width: 76, height: 84)
                    .background(Circle().fill(role.accent.opacity(0.28)).blur(radius: 15))
            }
            speech
        }
        .multilineTextAlignment(.leading)
    }

    private var speech: some View {
        let bubble = CrewSpeechBubble(hasTail: role != nil)
        let accent = role?.accent ?? UfuqTheme.accent
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 5) {
                Text(greeting == "Home" ? greeting : greeting + "!").font(.title2.bold())
                if let prompt {
                    Text(prompt)
                        .font(.subheadline.weight(.semibold))
                } else if incomplete {
                    Text("Some updates are unavailable.").font(.subheadline)
                } else if count == 0 {
                    Text("You’re all caught up!").font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if prompt != nil {
                Image(systemName: "chevron.right").font(.footnote.bold()).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .foregroundStyle(UfuqTheme.ink)
        .background(UfuqTheme.surface.opacity(0.7), in: bubble)
        .glassEffect(.regular.tint(accent.opacity(0.22)), in: bubble)
        .overlay(bubble.stroke(accent.opacity(0.5), lineWidth: 1))
        .contentShape(bubble)
        .accessibilityElement(children: .combine)
    }
}

private struct CrewSpeechBubble: Shape {
    let hasTail: Bool
    func path(in rect: CGRect) -> Path {
        let box = RoundedRectangle(cornerRadius: 18).path(in: rect)
        guard hasTail else { return box }
        var tail = Path()
        tail.addLines([CGPoint(x: rect.minX + 1, y: rect.midY - 9),
                       CGPoint(x: rect.minX - 10, y: rect.midY),
                       CGPoint(x: rect.minX + 1, y: rect.midY + 9)])
        tail.closeSubpath()
        return box.union(tail)
    }
}
